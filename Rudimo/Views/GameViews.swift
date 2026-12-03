import SwiftUI
import UIKit
import RudimoAudio

// MARK: - Tap pads

/// Two drum pads (L | R). Touches are captured in UIKit to get exact, multi-touch timestamps.
struct TapPads: View {
    @Environment(PracticeController.self) private var controller
    /// nil fills the height offered.
    var height: CGFloat? = 180

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                FlashingPad(hand: .left, hits: controller.padHits[.left] ?? 0)
                FlashingPad(hand: .right, hits: controller.padHits[.right] ?? 0)
            }
            Rectangle().fill(.black.opacity(0.5)).frame(width: 2)
            TouchCaptureView { hand, timestamp in
                controller.padTap(hand, timestamp: timestamp)
            }
        }
        .frame(height: height)
        .frame(maxHeight: height == nil ? .infinity : nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "드럼 패드. 왼쪽 절반은 왼손, 오른쪽 절반은 오른손"))
        .accessibilityAddTraits(.allowsDirectInteraction)
    }
}

/// A pad that lights up for a moment each time its hit count goes up.
private struct FlashingPad: View {
    let hand: Hand
    let hits: Int
    @State private var struck = false
    @State private var release: Task<Void, Never>?

    var body: some View {
        PadFace(hand: hand, struck: struck)
            .onChange(of: hits) {
                // Lit for as long as on the song stage. Setting it back within the same update, even
                // inside withAnimation, is coalesced away and never shows.
                struck = true
                release?.cancel()
                release = Task {
                    try? await Task.sleep(for: .milliseconds(120))
                    if !Task.isCancelled { struck = false }
                }
            }
    }
}

/// One half of the drum pads, the same on the song stage and in a challenge: its lane's color under the
/// hand's letter, filled while struck. It carries its own dark base so it also reads on a light sheet.
struct PadFace: View {
    let hand: Hand
    let struck: Bool

    var body: some View {
        let color = HighwayPaint.tint(hand)
        Text(verbatim: hand.rawValue)
            .font(.system(size: 34, weight: .black, design: .monospaced))
            .foregroundStyle(struck ? .black : color)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(struck ? color : color.opacity(0.14))
            .background(HighwayPaint.backdrop)
            .overlay(alignment: .bottom) { Rectangle().fill(color).frame(height: 4) }
    }
}

/// Hardware-keyboard pads for challenges: the F/D keys = left, J/K = right. Presses are caught in UIKit for
/// their event timestamps; SwiftUI's `onKeyPress` has none, and the time it runs lags the key press.
struct KeyboardPads: UIViewRepresentable {
    var isActive: Bool
    let onTap: (Hand, TimeInterval) -> Void

    func makeUIView(context: Context) -> KeyView {
        KeyView()
    }

    func updateUIView(_ view: KeyView, context: Context) {
        view.onTap = onTap
        view.isActive = isActive
    }

    final class KeyView: UIView {
        var onTap: ((Hand, TimeInterval) -> Void)?
        /// Takes the keyboard focus only when a challenge starts (or the view appears during one), so
        /// a user who moves focus elsewhere meanwhile, e.g. into a search field, keeps it there.
        var isActive = false {
            didSet { if isActive != oldValue { updateFocus() } }
        }

        override var canBecomeFirstResponder: Bool { isActive }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            updateFocus()
        }

        private func updateFocus() {
            // Becoming first responder only works once the view is in a window.
            DispatchQueue.main.async { [weak self] in
                guard let self, window != nil else { return }
                if isActive, !isFirstResponder {
                    becomeFirstResponder()
                } else if !isActive, isFirstResponder {
                    resignFirstResponder()
                }
            }
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            var unhandled = Set<UIPress>()
            for press in presses {
                // With ⌘, ⌃ or ⌥ held the key is a shortcut (⌘F switches hands), not a pad hit.
                let isShortcut = press.key.map { !$0.modifierFlags.isDisjoint(with: [.command, .control, .alternate]) } ?? false
                // Key positions, not characters: with a Korean (or any non-Latin) input source F types "ㄹ".
                switch isShortcut ? nil : press.key?.keyCode {
                case .keyboardF, .keyboardD: onTap?(.left, press.timestamp)
                case .keyboardJ, .keyboardK: onTap?(.right, press.timestamp)
                default: unhandled.insert(press)
                }
            }
            if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
        }
    }
}

/// Pedal mode outside challenges: ← ↑ Page Up act as the left pedal and → ↓ Page Down as the right one,
/// which is what two-pedal page turners send. Unlike `KeyboardPads` it stays on for a whole session, so it
/// keeps the keyboard focus in step with the screen: it lets go while a sheet or alert is up (their keys
/// are theirs) and takes it back once nothing covers the screen, but never from a text field such as the
/// library search. Keys with modifiers (⌘↑ is tempo +1) and every other key pass on.
struct PedalKeys: UIViewRepresentable {
    var isActive: Bool
    let onPedal: (_ left: Bool) -> Void

    func makeUIView(context: Context) -> PedalView {
        PedalView()
    }

    func updateUIView(_ view: PedalView, context: Context) {
        view.onPedal = onPedal
        view.isActive = isActive
    }

    final class PedalView: UIView {
        var onPedal: ((Bool) -> Void)?
        var isActive = false {
            didSet { if isActive != oldValue { updateFocus() } }
        }
        /// UIKit posts nothing when a sheet comes or goes, or when another responder takes the focus, so
        /// the focus is checked twice a second while pedal mode is on and the view is on screen.
        private var focusTimer: Timer?

        override var canBecomeFirstResponder: Bool { isActive }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            updateFocus()
        }

        private func updateFocus() {
            let watch = isActive && window != nil
            if watch, focusTimer == nil {
                focusTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.syncFocus() }
                }
            } else if !watch {
                focusTimer?.invalidate()
                focusTimer = nil
            }
            // Becoming first responder only works once the view is in a window.
            DispatchQueue.main.async { [weak self] in self?.syncFocus() }
        }

        /// True when pedals may act: on, in a window and not under a sheet or alert.
        private var eligible: Bool {
            guard isActive, let window else { return false }
            return window.rootViewController?.presentedViewController == nil
        }

        private func syncFocus() {
            if eligible {
                // Not from a text field, nor from a transport bar still on screen during a transition.
                let current = UIResponder.current
                if !isFirstResponder, !(current is UITextInput), !(current is PedalView) { becomeFirstResponder() }
            } else if isFirstResponder {
                resignFirstResponder()
            }
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            // A sheet can come up between two focus checks (the challenge result does by itself).
            guard eligible else {
                super.pressesBegan(presses, with: event)
                return
            }
            var unhandled = Set<UIPress>()
            for press in presses {
                guard let key = press.key, key.modifierFlags.isDisjoint(with: [.command, .control, .alternate, .shift]) else {
                    unhandled.insert(press)
                    continue
                }
                switch key.keyCode {
                case .keyboardLeftArrow, .keyboardUpArrow, .keyboardPageUp: onPedal?(true)
                case .keyboardRightArrow, .keyboardDownArrow, .keyboardPageDown: onPedal?(false)
                default: unhandled.insert(press)
                }
            }
            if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
        }
    }
}

private extension UIResponder {
    private static weak var found: UIResponder?

    /// The first responder of the key window, if any: an action sent to no target goes to it.
    static var current: UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(captureFirstResponder(_:)), to: nil, from: nil, for: nil)
        return found
    }

    @objc func captureFirstResponder(_ sender: Any?) {
        UIResponder.found = self
    }
}

// MARK: - Microphone

/// Shown instead of the tap pads when the microphone judges the hits.
struct MicrophoneListenView: View {
    @Environment(PracticeController.self) private var controller
    /// nil fills the height offered.
    var height: CGFloat? = 180
    @State private var pulse = false

    /// Under ~170 pt the full panel doesn't fit: a smaller icon and no caption.
    private var small: Bool { (height ?? .infinity) < 170 }

    var body: some View {
        let level = controller.micLevel
        VStack(spacing: small ? 8 : 14) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(pulse ? 0.45 : 0.12))
                    .frame(width: small ? 52 : 96, height: small ? 52 : 96)
                    .scaleEffect(pulse ? 1.12 : 1)
                Image(systemName: "mic.fill")
                    .font(.system(size: small ? 22 : 38, weight: .semibold))
                    .foregroundStyle(.tint)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15))
                    Capsule()
                        .fill(level > 0.5 ? Color.orange : Color.green)
                        .frame(width: geo.size.width * CGFloat(Self.meterValue(level)))
                }
            }
            .frame(height: 8)
            if !small {
                Text(String(localized: "연습 패드를 치세요 · 손 구분 없이 타이밍만 채점해요"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(small ? 10 : 16)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height ?? .infinity)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 24))
        .onChange(of: controller.hud.micHits) {
            pulse = true
            withAnimation(.easeOut(duration: 0.2)) { pulse = false }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "마이크로 듣는 중"))
    }

    /// Maps linear level to a 0–1 meter on a -60…0 dB scale.
    static func meterValue(_ level: Float) -> Double {
        guard level > 0 else { return 0 }
        let db = 20 * log10(Double(level))
        return min(1, max(0, (db + 60) / 60))
    }
}

/// Tap pads or the microphone view, depending on the running game's input.
struct ChallengeInputView: View {
    @Environment(PracticeController.self) private var controller
    var height: CGFloat?

    var body: some View {
        if controller.hud.input == .microphone {
            MicrophoneListenView(height: height)
        } else {
            TapPads(height: height)
        }
    }
}

// MARK: - HUD

struct GameHUDView: View {
    @Environment(PracticeController.self) private var controller
    let rudiment: Rudiment
    var large = false
    /// One slim row for screens without height to spare (a landscape phone).
    var slim = false

    var body: some View {
        let hud = controller.hud
        let total = rudiment.strokes.count * controller.challengeCycles(for: rudiment)
        VStack(spacing: 6) {
            HStack(alignment: .center, spacing: 12) {
                // The transport bar is hidden during a challenge, so the way out is up here, out of
                // reach of thumbs playing the pads.
                Button {
                    controller.stop()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: large ? 18 : 15, weight: .bold))
                        .frame(width: large ? 44 : 38, height: large ? 44 : 38)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .tint(.white)
                .accessibilityLabel(String(localized: "정지"))
                .keyboardShortcut(.space, modifiers: [])
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(hud.score)")
                        .font(.system(size: slim ? 22 : (large ? 38 : 28), weight: .heavy, design: .monospaced))
                        // On a narrow stage the HUD's numbers and words shrink; they never break in two.
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .contentTransition(.numericText(value: Double(hud.score)))
                        // The screenshot script finds the HUD's parts by these identifiers.
                        .accessibilityIdentifier("hud-score")
                    if !slim {
                        Text(String(localized: "점수")).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 4)
                JudgmentFlash(judgment: hud.lastJudgment, serial: hud.judgmentSerial, large: large)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("hud-judgment")
                Spacer(minLength: 4)
                ComboCounter(combo: hud.combo, multiplier: hud.multiplier, fever: hud.isFever, large: large, slim: slim)
                    .accessibilityIdentifier("hud-combo")
            }
            ProgressView(value: Double(min(hud.judged, total)), total: Double(max(total, 1)))
                .tint(hud.isFever ? HandPalette.apricot : HandPalette.mint)
            if !slim {
                HUDStats(accuracy: hud.accuracy, bpm: Int(controller.playback.bpm),
                         note: hud.input == .microphone ? String(localized: "마이크 · 손 구분 없음") : nil)
            }
        }
        .animation(.snappy, value: hud.score)
        .animation(.easeInOut(duration: 0.3), value: hud.isFever)
    }
}

/// Under the progress bar: accuracy, tempo and stars, and with the microphone the note that hands are
/// not told apart. On one line where that fits; otherwise the note goes under the numbers, then the
/// tempo too, and last everything gets a line of its own. Nothing is shrunk or cut short to stay on
/// one line: next to the numbers the note used to end in an ellipsis on a phone, in the longer
/// languages.
struct HUDStats: View {
    let accuracy: Double
    let bpm: Int
    /// What the microphone does not do, while it is the input.
    var note: String?

    var body: some View {
        Group {
            if let note {
                ViewThatFits(in: .horizontal) {
                    line { accuracyLabel; tempoLabel; label(note) }
                    // The note under the numbers, in as many lines as it needs. It is not one of
                    // the things the numbers' arrangement is chosen by: among the candidates it
                    // counted with the width of its single line, and a note too long for one line
                    // threw out every arrangement but the last.
                    VStack(alignment: .leading, spacing: 2) {
                        numbers
                        wrapped(note)
                    }
                }
            } else {
                numbers
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    /// Accuracy, tempo and stars: on one line, or the tempo under the accuracy, or a line each
    /// (smaller, if even that is too wide).
    private var numbers: some View {
        ViewThatFits(in: .horizontal) {
            line { accuracyLabel; tempoLabel }
            VStack(alignment: .leading, spacing: 2) {
                line { accuracyLabel }
                tempoLabel
            }
            VStack(alignment: .leading, spacing: 2) {
                Group { accuracyLabel; tempoLabel }.minimumScaleFactor(0.5)
                stars
            }
        }
    }

    /// Texts on the left, the stars on the right.
    private func line<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack {
            content()
            Spacer()
            stars
        }
    }

    // Each number keeps the width of its widest value: the arrangement is chosen by width, and it
    // must not change mid-run when the accuracy loses a digit, or at the start, when the tempo
    // goes from the 0 of the first moment to its three digits.
    private var accuracyLabel: some View {
        steady(String(localized: "정확도 \(percentText(accuracy))"), widest: String(localized: "정확도 \(percentText(1))"))
    }

    /// The transport bar, which shows the tempo, is hidden during a challenge.
    private var tempoLabel: some View {
        steady(String(localized: "\(bpm) BPM"), widest: String(localized: "\(max(bpm, 100)) BPM"))
    }

    private func steady(_ text: String, widest: String) -> some View {
        Text(widest)
            .hidden()
            .accessibilityHidden(true)
            .overlay(alignment: .leading) { Text(text) }
    }

    private var stars: some View {
        StarsView(stars: ScoreKeeper.stars(for: accuracy), size: 14)
    }

    private func label(_ note: String) -> some View {
        Label(note, systemImage: "mic.fill")
    }

    /// The note with as many lines as it needs.
    private func wrapped(_ note: String) -> some View {
        label(note)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Combo count with its score multiplier; at the top multiplier it turns into "FEVER".
private struct ComboCounter: View {
    let combo: Int
    let multiplier: Int
    let fever: Bool
    var large: Bool
    var slim = false
    @State private var bump = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if multiplier > 1 {
                    Text(verbatim: "x\(multiplier)")
                        .font(.system(size: large ? 18 : 14, weight: .black, design: .monospaced))
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(fever ? Color.orange : Color.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                        .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                }
                Text("\(combo)")
                    .font(.system(size: slim ? 22 : (large ? 38 : 28), weight: .heavy, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(fever ? AnyShapeStyle(LinearGradient(colors: [.orange, .red], startPoint: .top,
                                                                           endPoint: .bottom))
                                     : AnyShapeStyle(combo >= 10 ? Color.orange : Color.primary))
                    .contentTransition(.numericText(value: Double(combo)))
                    .scaleEffect(bump)
            }
            if !slim || fever {
                comboCaption
            }
        }
        .animation(.snappy, value: multiplier)
        .onChange(of: multiplier) { old, new in
            // A new multiplier step gets a pop.
            guard new > old, !reduceMotion else { return }
            bump = 1.35
            withAnimation(.spring(duration: 0.35, bounce: 0.5)) { bump = 1 }
        }
        .accessibilityElement(children: .combine)
    }

    private var comboCaption: some View {
        HStack(spacing: 3) {
            if fever { Image(systemName: "flame.fill").foregroundStyle(.orange) }
            Text(fever ? String(localized: "피버") : String(localized: "콤보"))
        }
        .font(.caption2.weight(fever ? .bold : .regular))
        .foregroundStyle(fever ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
    }
}

private struct JudgmentFlash: View {
    let judgment: Judgment?
    let serial: Int
    var large: Bool
    @State private var scale = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if let judgment {
                Text(judgment.grade.title)
                    .font(.system(size: large ? 30 : 22, weight: .black, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(judgment.grade.color)
                if let offset = judgment.offsetMs, judgment.grade != .perfect {
                    Text(offset < 0 ? String(localized: "빠름 \(Int(-offset))ms") : String(localized: "느림 \(Int(offset))ms"))
                        .font(.caption2.monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(String(localized: "준비")).font(.headline).foregroundStyle(.secondary)
            }
        }
        .scaleEffect(scale)
        .onChange(of: serial) {
            guard !reduceMotion else { return }
            scale = 1.25
            withAnimation(.spring(duration: 0.25)) { scale = 1 }
        }
    }
}

struct StarsView: View {
    let stars: Int
    var size: CGFloat = 16

    var body: some View {
        HStack(spacing: size * 0.15) {
            ForEach(0..<3, id: \.self) { index in
                Image(systemName: index < stars ? "star.fill" : "star")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(index < stars ? Color.yellow : Color.secondary.opacity(0.5))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "별 \(stars)개"))
    }
}

// MARK: - Result

struct ChallengeResultView: View {
    @Environment(PracticeController.self) private var controller
    @Environment(UserLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    let outcome: ChallengeOutcome
    @State private var revealedStars = 0
    @State private var showRank = false
    @State private var shownScore = 0
    @State private var showStamp = false
    /// Level and bar fill shown by the XP bar while it animates from before the run to after it.
    @State private var shownLevel = 1
    @State private var levelFill = 0.0
    @State private var leveledUp = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(outcome: ChallengeOutcome) {
        self.outcome = outcome
        let before = Leveling.level(for: outcome.xpBefore)
        _shownLevel = State(initialValue: before.level)
        _levelFill = State(initialValue: Double(before.progress) / Double(max(1, before.needed)))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Text(verbatim: outcome.rank.rawValue)
                        .font(.system(size: 110, weight: .black, design: .rounded))
                        .foregroundStyle(outcome.rank.gradient)
                        .shadow(color: outcome.rank.color.opacity(0.35), radius: 16)
                        .scaleEffect(showRank ? 1 : (reduceMotion ? 1 : 2.2))
                        .opacity(showRank ? 1 : 0)
                        .padding(.top, 8)
                        .accessibilityLabel(String(localized: "등급 \(outcome.rank.rawValue)"))
                    StarsView(stars: revealedStars, size: 36)
                    if outcome.isFullCombo {
                        ComboStamp(allPerfect: outcome.isAllPerfect)
                            // Laid out from the start so nothing jumps when it lands.
                            .scaleEffect(showStamp || reduceMotion ? 1 : 1.8)
                            .opacity(showStamp ? 1 : 0)
                    }
                    Text(headline)
                        .font(.title2.bold())
                    Text("\(shownScore)")
                        .font(.system(size: 44, weight: .heavy, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(value: Double(shownScore)))
                        .accessibilityLabel(String(localized: "점수 \(outcome.score)"))
                    HStack(spacing: 8) {
                        if outcome.newBestScore { badge(String(localized: "최고 점수!"), color: .orange) }
                        if outcome.newBestStars { badge(String(localized: "별 기록 갱신"), color: .yellow) }
                        if outcome.clearedLadder { badge(String(localized: "\(outcome.bpm) BPM 클리어"), color: .green) }
                        if outcome.completedDaily { badge(String(localized: "오늘의 챌린지 완료"), color: .orange) }
                    }

                    if outcome.xpEarned > 0 {
                        ResultXPBar(level: shownLevel, fill: levelFill, earned: outcome.xpEarned, leveledUp: leveledUp)
                    }

                    Grid(horizontalSpacing: 24, verticalSpacing: 10) {
                        GridRow {
                            metric(String(localized: "정확도"), "\(Int((outcome.accuracy * 100).rounded()))%")
                            metric(String(localized: "최대 콤보"), "\(outcome.maxCombo)")
                        }
                    }

                    VStack(spacing: 6) {
                        ForEach(Grade.allCases, id: \.self) { grade in
                            HStack {
                                Text(grade.title)
                                Spacer()
                                Text("\(outcome.counts[grade] ?? 0)").monospacedDigit()
                            }
                        }
                    }
                    .padding()
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))

                    if outcome.analysis.histogram.contains(where: { $0.count > 0 }) {
                        TimingAnalysisView(analysis: outcome.analysis,
                                           rudiment: outcome.rudimentID.flatMap { library.rudiment(id: $0) },
                                           showHands: !outcome.microphone)
                    }

                    if outcome.accuracy < ScoreKeeper.ladderPassAccuracy {
                        Text(String(localized: "정확도 \(percentText(ScoreKeeper.ladderPassAccuracy)) 이상이면 다음 템포가 열려요."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    VStack(spacing: 10) {
                        if outcome.accuracy >= ScoreKeeper.ladderPassAccuracy {
                            Button {
                                dismiss()
                                controller.startChallenge(bpm: outcome.bpm + PracticeController.ladderStep)
                            } label: {
                                Label(String(localized: "다음 단계 · \(outcome.bpm + PracticeController.ladderStep) BPM"),
                                      systemImage: "arrow.up.forward")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        Button {
                            dismiss()
                            controller.startChallenge(bpm: outcome.bpm)
                        } label: {
                            Label(String(localized: "다시 도전 · \(outcome.bpm) BPM"), systemImage: "arrow.counterclockwise")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .controlSize(.large)
                }
                .padding()
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(String(localized: "챌린지 결과"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "닫기")) { dismiss() }
                }
            }
        }
        .task { await reveal() }
        .sensoryFeedback(.success, trigger: revealedStars)
        .sensoryFeedback(.success, trigger: leveledUp) { _, new in new }
    }

    /// The rank slams in, the score counts up, the stars pop one by one, a full combo is stamped, and
    /// the XP bar fills, levelling up on the way. Stops when the sheet closes.
    private func reveal() async {
        let before = Leveling.level(for: outcome.xpBefore)
        let after = Leveling.level(for: outcome.xpBefore + outcome.xpEarned)

        func pause(_ milliseconds: Int) async -> Bool {
            (try? await Task.sleep(for: .milliseconds(milliseconds))) != nil
        }
        controller.playGameSound(.rank(top: outcome.rank == .s))
        withAnimation(.spring(duration: 0.45, bounce: 0.45)) { showRank = true }
        let steps = 24
        for step in 1...steps {
            guard await pause(reduceMotion ? 0 : 30) else { return }
            withAnimation(.snappy(duration: 0.1)) { shownScore = outcome.score * step / steps }
        }
        for star in 0..<outcome.stars {
            guard await pause(250) else { return }
            controller.playGameSound(.star(star))
            withAnimation(.spring(duration: 0.35, bounce: 0.5)) { revealedStars = star + 1 }
        }
        if outcome.isFullCombo {
            guard await pause(350) else { return }
            controller.playGameSound(.fullCombo)
            withAnimation(.spring(duration: 0.3, bounce: 0.35)) { showStamp = true }
        }
        guard outcome.xpEarned > 0, await pause(400) else { return }
        if after.level > before.level {
            withAnimation(.easeIn(duration: 0.5)) { levelFill = 1 }
            guard await pause(550) else { return }
            controller.playGameSound(.levelUp)
            levelFill = 0
            withAnimation(.spring(duration: 0.4, bounce: 0.5)) {
                shownLevel = after.level
                leveledUp = true
            }
            // Shown here, so the banner would only repeat it. Closing earlier leaves the banner to tell.
            library.dismissLevelCelebrations()
            AccessibilityNotification.Announcement(String(localized: "레벨 \(after.level) 달성!")).post()
        }
        withAnimation(.easeOut(duration: 0.6)) { levelFill = Double(after.progress) / Double(max(1, after.needed)) }
    }

    private var headline: String {
        switch outcome.stars {
        case 3: String(localized: "완벽해요!")
        case 2: String(localized: "아주 좋아요")
        case 1: String(localized: "클리어")
        default: String(localized: "조금만 더!")
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.bold().monospacedDigit())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption.weight(.bold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.2), in: Capsule())
            .foregroundStyle(color)
    }
}

/// "FULL COMBO" (no note dropped the combo) or "ALL PERFECT" stamped under the stars.
private struct ComboStamp: View {
    let allPerfect: Bool

    var body: some View {
        Text(verbatim: allPerfect ? "ALL PERFECT" : "FULL COMBO")
            .font(.system(size: 22, weight: .black, design: .rounded))
            .tracking(1.5)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(
                LinearGradient(colors: allPerfect ? [.pink, .purple, .blue] : [.yellow, .orange],
                               startPoint: .leading, endPoint: .trailing),
                in: Capsule())
            .shadow(color: (allPerfect ? Color.purple : .orange).opacity(0.4), radius: 8)
            .rotationEffect(.degrees(-4))
    }
}

/// The run's XP filling the level bar; the level number pops when it goes up.
private struct ResultXPBar: View {
    let level: Int
    let fill: Double
    let earned: Int
    let leveledUp: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(String(localized: "레벨 \(level)"))
                    .font(.headline.monospacedDigit())
                    .contentTransition(.numericText(value: Double(level)))
                if leveledUp {
                    Text(verbatim: "LEVEL UP!")
                        .font(.caption.weight(.black))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.orange, in: Capsule())
                        .foregroundStyle(.white)
                        .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                }
                Spacer()
                Text(verbatim: "+\(earned) XP")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.orange)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15))
                    Capsule()
                        .fill(LinearGradient(colors: [.yellow, .orange], startPoint: .leading, endPoint: .trailing))
                        .frame(width: geo.size.width * CGFloat(min(1, max(0, fill))))
                }
            }
            .frame(height: 10)
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "레벨 \(level)") + ", +\(earned) XP" + (leveledUp ? ", LEVEL UP!" : ""))
    }
}

extension ChallengeRank {
    var color: Color {
        switch self {
        case .s: .orange
        case .a: .green
        case .b: .teal
        case .c: .blue
        case .d: .gray
        }
    }

    var gradient: LinearGradient {
        switch self {
        case .s: LinearGradient(colors: [.yellow, .orange, .red], startPoint: .top, endPoint: .bottom)
        default: LinearGradient(colors: [color.opacity(0.8), color], startPoint: .top, endPoint: .bottom)
        }
    }
}

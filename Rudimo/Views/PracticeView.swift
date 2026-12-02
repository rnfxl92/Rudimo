import SwiftUI
import RudimoAudio

struct PracticeView: View {
    @Environment(PracticeController.self) private var controller
    @Environment(UserLibrary.self) private var library
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Binding var sheet: SheetKind?
    let openSongStage: () -> Void
    @State private var showOptions = false
    @State private var historyRudiment: Rudiment?

    @State private var width: CGFloat = 0
    /// What the scroll view shows between the navigation bar and the transport bar, and how much of
    /// it the line above the cards takes: the highway card is sized to the rest.
    @State private var visibleHeight: CGFloat = 0
    @State private var headerHeight: CGFloat = 0
    /// Whether the highway had the screen to itself the last time it was laid out (see `highwayLayout`).
    @State private var highwayWasAlone = false

    /// The roomy layout needs the width, not just a regular size class: next to an open sidebar on an
    /// iPad mini or an unfolded phone the detail column is about as narrow as a phone screen.
    private var isRegular: Bool { horizontalSizeClass == .regular && width >= Self.wideLayoutWidth }
    static let wideLayoutWidth: CGFloat = 640
    /// Tempo and quick options share a row only when each half still fits the five tempo buttons; next
    /// to the sidebar on a portrait iPad (about 700 pt) they wrapped "TAP" and "+5" letter by letter.
    private var panelsSideBySide: Bool { isRegular && width >= Self.sideBySidePanelsWidth }
    static let sideBySidePanelsWidth: CGFloat = 860
    private var inChallenge: Bool { controller.gameMode == .challenge }

    /// How the notation card shows the highway.
    enum HighwayLayout: Equatable {
        /// The card fits under the header and takes the height the screen has left.
        case card(height: CGFloat)
        /// A short screen (a landscape phone): the highway alone gets the screen's height, and the
        /// screen scrolls to it when playback starts.
        case alone(highway: CGFloat)
    }

    /// `visible` is the scroll view's height and `header` the line above the card.
    nonisolated static func highwayLayout(visible: CGFloat, header: CGFloat, padding: CGFloat, spacing: CGFloat,
                                          wasAlone: Bool = false) -> HighwayLayout {
        // What is left under the header, ending 12 pt above the transport bar.
        let under = visible - padding - header - spacing - 12
        // The card needs 300 pt: its pickers, the sticking and a highway worth watching. On a
        // landscape phone, or under a tall header, a card that tall hid the judgment line under the
        // transport bar. Once the highway has the screen it keeps it until the card would fit with
        // 80 pt to spare: a header that gains and loses a line while playing (random mode names the
        // next rudiment) must not turn the layout over each time.
        if under >= (wasAlone ? 380 : 300) { return .card(height: under) }
        return .alone(highway: max(180, visible - 16))
    }

    /// How the highway is laid out at the moment; nil while another notation is shown or before
    /// the screen has been measured.
    private var currentHighwayLayout: HighwayLayout? {
        guard controller.settings.notationStyle == .highway, visibleHeight > 0 else { return nil }
        return Self.highwayLayout(visible: visibleHeight, header: headerHeight, padding: isRegular ? 28 : 16,
                                  spacing: isRegular ? 24 : 16, wasAlone: highwayWasAlone)
    }

    /// A highway as tall as the screen can't be seen whole under the header: while it plays, the
    /// screen moves to it.
    private var focusesHighway: Bool {
        if case .alone = currentHighwayLayout { return controller.isPlaying }
        return false
    }

    private static let highwayID = "practice-highway"
    private static let topID = "practice-top"

    var body: some View {
        Group {
            if let rudiment = controller.activeRudiment {
                content(rudiment)
            } else {
                ContentUnavailableView(String(localized: "루디먼트를 선택하세요"), systemImage: "music.note.list",
                                       description: Text(String(localized: "왼쪽 목록에서 연습할 루디먼트를 고르세요.")))
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .sheet(isPresented: $showOptions) {
            SettingsView(practiceOnly: true)
        }
        .sheet(item: $historyRudiment) { rudiment in
            ChallengeHistoryView(rudiment: rudiment)
        }
        .sheet(isPresented: Binding(get: { controller.challengeResult != nil },
                                    set: { if !$0 { controller.challengeResult = nil } })) {
            if let outcome = controller.challengeResult {
                ChallengeResultView(outcome: outcome)
            }
        }
    }

    private func content(_ rudiment: Rudiment) -> some View {
        Group {
            if inChallenge {
                ChallengeStageView(rudiment: rudiment, large: isRegular)
                    .transition(.opacity)
            } else {
                practice(rudiment)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: inChallenge)
        .safeAreaInset(edge: .bottom) {
            // A challenge has its own stop button: with the bar under the pads, a thumb that slipped
            // off a pad ended the run.
            if !inChallenge {
                TransportBar(large: isRegular)
            }
        }
        .background {
            KeyboardPads(isActive: inChallenge) { hand, timestamp in
                controller.padTap(hand, timestamp: timestamp)
            }
        }
        .overlay(alignment: .top) {
            if controller.showPostureReminder {
                postureBanner
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: controller.showPostureReminder)
        .navigationTitle(rudiment.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    library.toggleFavorite(rudiment.id)
                } label: {
                    let favorite = library.stats(for: rudiment.id).favorite
                    Label(String(localized: "즐겨찾기"), systemImage: favorite ? "star.fill" : "star")
                }
                Button {
                    showOptions = true
                } label: {
                    Label(String(localized: "연습 옵션"), systemImage: "slider.horizontal.3")
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }

    /// Practice (and the challenge entry) when no challenge is running: the notation first, what the
    /// rudiment is, then the controls in the order they are reached for.
    private func practice(_ rudiment: Rudiment) -> some View {
        let spacing: CGFloat = isRegular ? 24 : 16
        let padding: CGFloat = isRegular ? 28 : 16
        // The highway is a game board: it takes the height the screen has left, so its judgment line
        // sits just above the transport bar. The other cards follow below it.
        var cardHeight: CGFloat?
        var highwayHeight: CGFloat?
        switch currentHighwayLayout {
        case .card(let height): cardHeight = height
        case .alone(let highway): highwayHeight = highway
        case nil: break
        }
        return ScrollViewReader { proxy in
            ScrollView {
                cards(rudiment, spacing: spacing, cardHeight: cardHeight, highwayHeight: highwayHeight)
                    .padding(padding)
                    .frame(maxWidth: 1100)
                    .frame(maxWidth: .infinity)
                    .id(Self.topID)
            }
            // The scroll view's frame already ends at the navigation bar and the transport bar.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { visibleHeight = $0 }
            .onChange(of: currentHighwayLayout) { _, layout in
                if case .alone = layout { highwayWasAlone = true } else { highwayWasAlone = false }
            }
            .onChange(of: headerHeight) {
                // The header above a highway that has the screen grew or shrank (a lead switch adds a
                // line): bring the highway back into place.
                guard focusesHighway else { return }
                Task { @MainActor in
                    guard focusesHighway else { return }
                    withAnimation(.snappy) { proxy.scrollTo(Self.highwayID, anchor: .center) }
                }
            }
            .onChange(of: focusesHighway) {
                // On the next turn: when the highway was only just selected or the screen just
                // turned, the new layout has to be in place before it can be scrolled to. The state
                // is read again then, should it have changed once more meanwhile.
                Task { @MainActor in
                    guard controller.isPlaying else { return }
                    withAnimation(.snappy) {
                        if focusesHighway {
                            proxy.scrollTo(Self.highwayID, anchor: .center)
                        } else {
                            // Back to a layout that fits under the header (another notation, or the
                            // screen turned upright) while still playing: show it from the top.
                            proxy.scrollTo(Self.topID, anchor: .top)
                        }
                    }
                }
            }
        }
    }

    private func cards(_ rudiment: Rudiment, spacing: CGFloat, cardHeight: CGFloat?, highwayHeight: CGFloat?) -> some View {
        VStack(spacing: spacing) {
            header(rudiment)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
            notationCard(rudiment, highwayHeight: highwayHeight)
                .frame(height: cardHeight)
            if let guide = rudiment.guide {
                RudimentGuideCard(guide: guide, large: isRegular)
            }
            if panelsSideBySide {
                HStack(alignment: .top, spacing: 24) {
                    TempoPanel(large: true)
                        .frame(maxWidth: .infinity)
                    QuickOptionsPanel(showOptions: $showOptions)
                        .frame(maxWidth: .infinity)
                }
            } else {
                TempoPanel(large: isRegular)
                QuickOptionsPanel(showOptions: $showOptions)
            }
            ChallengeCard(rudiment: rudiment, historyRudiment: $historyRudiment, openSongStage: openSongStage)
        }
    }

    /// One line under the title: what kind of rudiment this is, and on the trailing side what is
    /// playing. The playing side is always laid out and only shown during playback, so pressing play
    /// moves nothing on the screen.
    private func header(_ rudiment: Rudiment) -> some View {
        let playback = controller.playback
        let meta = [rudiment.category.title, rudiment.number.map { "PAS #\($0)" },
                    String(localized: "\(rudiment.beats)박 반복")].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label {
                    Text(verbatim: meta)
                } icon: {
                    Image(systemName: rudiment.category.symbol)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    // Auto-flip turns the lead over while playing: its label is laid out for as long as
                    // the mode is on, so a flip changes no heights.
                    if controller.settings.autoFlipEvery > 0 {
                        Label(String(localized: "왼손 리드"), systemImage: "arrow.left.arrow.right")
                            .foregroundStyle(Hand.left.color)
                            .opacity(controller.flipped ? 1 : 0)
                            .accessibilityHidden(!controller.flipped)
                    }
                    if controller.settings.gapClick.enabled {
                        Label(String(localized: "혼자 유지"), systemImage: "speaker.slash")
                            .foregroundStyle(.orange)
                            .opacity(controller.isPlaying && playback.bar?.isGap == true ? 1 : 0)
                            .accessibilityHidden(!(controller.isPlaying && playback.bar?.isGap == true))
                    }
                    // Room for three digits, so a growing count doesn't rewrap the line beside it.
                    ZStack(alignment: .trailing) {
                        Text(String(localized: "반복 \(888)")).hidden()
                        Text(String(localized: "반복 \(playback.cycle + 1)"))
                    }
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .opacity(controller.isPlaying ? 1 : 0)
                    .accessibilityHidden(!controller.isPlaying)
                }
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            }
            modes
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The practice modes that change what is on the staff or what is heard, when any is on.
    @ViewBuilder private var modes: some View {
        let random = controller.settings.random.enabled
        let oneHand = controller.settings.handMode != .both
        // With auto-flip on, the lead is shown on the line above instead (see `header`).
        let leftLead = controller.flipped && controller.settings.autoFlipEvery == 0
        if random || leftLead || oneHand {
            FlowLayout(spacing: 12) {
                if random {
                    Label {
                        if let next = controller.nextRudiment, controller.isPlaying {
                            Text(String(localized: "다음: \(next.name)"))
                        } else {
                            Text(String(localized: "랜덤 모드 · \(controller.settings.random.everyCycles)회마다 변경"))
                        }
                    } icon: {
                        Image(systemName: "shuffle")
                    }
                    .foregroundStyle(.tint)
                }
                if leftLead {
                    Label(String(localized: "왼손 리드"), systemImage: "arrow.left.arrow.right")
                        .foregroundStyle(Hand.left.color)
                }
                if oneHand {
                    Label(controller.settings.handMode.title, systemImage: "hand.raised")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption.weight(.semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func notationCard(_ rudiment: Rudiment, highwayHeight: CGFloat?) -> some View {
        let playback = controller.playback
        let bar = playback.bar
        let isThisRudiment = playback.rudimentID == rudiment.id && bar != nil && bar?.isCountIn == false
        let highway = controller.settings.notationStyle == .highway
        return VStack(alignment: .leading, spacing: 12) {
            NotationStylePicker()
            RudimentNotation(rudiment: rudiment, playheadTick: isThisRudiment ? playback.tick : nil, large: isRegular,
                             highwayFills: true, highwayHeight: highwayHeight)
                .id(Self.highwayID)
        }
        .padding(isRegular ? 24 : 16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            // The highway counts in over its own lanes.
            if !highway, let bar, bar.isCountIn {
                let remaining = bar.ticks / Timing.ticksPerBeat - Int(playback.tick) / Timing.ticksPerBeat
                Text("\(remaining)")
                    .font(.system(size: isRegular ? 120 : 80, weight: .heavy, design: .rounded))
                    .foregroundStyle(.tint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: remaining)
            }
        }
    }

    private var postureBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "figure.stand")
                .font(.title2)
            VStack(alignment: .leading) {
                Text(String(localized: "자세를 확인하세요")).font(.headline)
                Text(String(localized: "어깨 힘을 빼고, 손목과 스틱 높이를 점검하세요.")).font(.caption)
            }
            Spacer()
            Button(String(localized: "확인")) { controller.dismissPostureReminder() }
                .buttonStyle(.borderedProminent)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .padding()
    }
}

// MARK: - Tempo

struct TempoPanel: View {
    @Environment(PracticeController.self) private var controller
    @Environment(UserLibrary.self) private var library
    var large: Bool

    var body: some View {
        @Bindable var controller = controller
        VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(controller.bpm)")
                    .font(.system(size: large ? 88 : 64, weight: .bold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText(value: Double(controller.bpm)))
                    .animation(.snappy, value: controller.bpm)
                Text("BPM")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(localized: "템포"))
            .accessibilityValue(String(localized: "\(controller.bpm) BPM"))
            // Swipe up/down with VoiceOver to change the tempo.
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: controller.nudgeTempo(1)
                case .decrement: controller.nudgeTempo(-1)
                @unknown default: break
                }
            }

            HStack(spacing: 10) {
                nudge(-5)
                nudge(-1)
                Button {
                    controller.tapTempo()
                } label: {
                    Text("TAP")
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: large ? 52 : 44)
                }
                .buttonStyle(.bordered)
                .keyboardShortcut("t", modifiers: .command)
                nudge(1)
                nudge(5)
            }

            Slider(value: Binding(get: { Double(controller.bpm) }, set: { controller.bpm = Int($0.rounded()) }),
                   in: SequencerCore.minBPM...SequencerCore.maxBPM, step: 1) {
                Text(String(localized: "템포"))
            } minimumValueLabel: {
                Text("\(Int(SequencerCore.minBPM))").font(.caption2)
            } maximumValueLabel: {
                Text("\(Int(SequencerCore.maxBPM))").font(.caption2)
            }

            if let rudiment = controller.selectedRudiment {
                let stats = library.stats(for: rudiment.id)
                HStack {
                    statPill(String(localized: "기본"), value: rudiment.defaultTempo) { controller.resetToDefaultTempo() }
                    if let last = stats.lastBPM {
                        statPill(String(localized: "최근"), value: last) { controller.bpm = last }
                    }
                    if let best = stats.bestBPM {
                        statPill(String(localized: "최고"), value: best) { controller.bpm = best }
                    }
                }
            }

            if controller.settings.accel.enabled {
                let accel = controller.settings.accel
                Label {
                    Text(accel.mode == .free
                         ? String(localized: "가속: \(accel.startBPM)부터 \(accel.everyCycles)회마다 +\(accel.stepBPM)")
                         : String(localized: "가속: \(accel.startBPM) → \(accel.targetBPM) · \(accel.everyCycles)회마다 ±\(accel.stepBPM)"))
                } icon: {
                    Image(systemName: "speedometer")
                }
                .font(.subheadline)
                .foregroundStyle(.tint)
            }
        }
        .padding(large ? 24 : 16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
    }

    private func nudge(_ delta: Int) -> some View {
        Button {
            controller.nudgeTempo(delta)
        } label: {
            Text(delta > 0 ? "+\(delta)" : "\(delta)")
                .font(.headline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: large ? 52 : 44)
        }
        .buttonStyle(.bordered)
        .buttonRepeatBehavior(.enabled)
        .modifier(TempoShortcut(delta: delta))
    }

    private func statPill(_ title: String, value: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text("\(value)").font(.subheadline.monospacedDigit().weight(.semibold))
                Text(title).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(.secondary)
    }
}

private struct TempoShortcut: ViewModifier {
    let delta: Int

    func body(content: Content) -> some View {
        switch delta {
        case 1: content.keyboardShortcut(.upArrow, modifiers: .command)
        case -1: content.keyboardShortcut(.downArrow, modifiers: .command)
        case 5: content.keyboardShortcut(.upArrow, modifiers: [.command, .shift])
        case -5: content.keyboardShortcut(.downArrow, modifiers: [.command, .shift])
        default: content
        }
    }
}

// MARK: - Quick options

/// The switches reached for between repetitions, as small chips. Everything else is in the options
/// sheet, which the title opens.
struct QuickOptionsPanel: View {
    @Environment(PracticeController.self) private var controller
    @Environment(\.colorScheme) private var colorScheme
    @Binding var showOptions: Bool

    var body: some View {
        @Bindable var controller = controller
        VStack(alignment: .leading, spacing: 12) {
            Button {
                showOptions = true
            } label: {
                HStack(spacing: 4) {
                    Text(String(localized: "연습 옵션"))
                        .font(.headline)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Picker(String(localized: "손"), selection: $controller.settings.handMode) {
                ForEach(HandMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            FlowLayout(spacing: 8) {
                chip(String(localized: "메트로놈"), systemImage: "metronome", isOn: $controller.settings.metronomeOn)
                chip(String(localized: "드럼 소리"), systemImage: "speaker.wave.2", isOn: $controller.settings.drumSoundOn)
                chip(String(localized: "카운트인"), systemImage: "4.circle",
                     isOn: Binding(get: { controller.settings.countInBeats > 0 },
                                   set: { controller.settings.countInBeats = $0 ? 4 : 0 }))
                chip(String(localized: "가속 모드"), systemImage: "speedometer", isOn: $controller.settings.accel.enabled)
                chip(String(localized: "랜덤"), systemImage: "shuffle", isOn: $controller.settings.random.enabled)
                chip(String(localized: "자동 좌우 전환"), systemImage: "arrow.left.arrow.right.circle",
                     isOn: Binding(get: { controller.settings.autoFlipEvery > 0 },
                                   set: { controller.settings.autoFlipEvery = $0 ? 4 : 0 }))
                chip(String(localized: "갭 클릭"), systemImage: "speaker.slash", isOn: $controller.settings.gapClick.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack {
                Label(String(localized: "반주"), systemImage: "music.note.house")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Picker(String(localized: "반주"), selection: $controller.settings.groove) {
                    ForEach(GrooveStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
            }
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
    }

    private func chip(_ title: String, systemImage: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            // Two lines for a name wider than the card at large text sizes; otherwise it would be cut.
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .toggleStyle(.button)
        .buttonStyle(ChipStyle(isOn: isOn.wrappedValue, dark: colorScheme == .dark))
        .accessibilityValue(isOn.wrappedValue ? String(localized: "켜짐") : String(localized: "꺼짐"))
    }
}

/// An option chip: filled with the accent color while on, a pale shape with a grey label while off.
/// The system's toggled bordered button only changes hue; these differ in lightness by about 4:1, so
/// the state reads without seeing the color. Both labels stay above 4.5:1 on their fill.
private struct ChipStyle: ButtonStyle {
    let isOn: Bool
    let dark: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            // The accent color is deep in light mode and light in dark mode: white reads on the one,
            // black on the other.
            .foregroundStyle(isOn ? (dark ? Color.black : Color.white) : Color.primary.opacity(0.7))
            .background(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.fill.tertiary), in: Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Capsule())
    }
}

// MARK: - Challenge entry

struct ChallengeCard: View {
    @Environment(PracticeController.self) private var controller
    @Environment(UserLibrary.self) private var library
    let rudiment: Rudiment
    /// Owned by the practice screen: the card is rebuilt when the layout switches between narrow
    /// and wide, which would otherwise close an open history sheet.
    @Binding var historyRudiment: Rudiment?
    let openSongStage: () -> Void

    var body: some View {
        let stats = library.stats(for: rudiment.id)
        let ladder = controller.ladderTarget(for: rudiment)
        let hasRecord = stats.currentBestScore != nil || stats.bestAccuracy != nil || stats.ladderBPM != nil
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(String(localized: "챌린지"), systemImage: "gamecontroller.fill")
                    .font(.headline)
                Spacer()
                if library.challengeHistory[rudiment.id]?.isEmpty == false {
                    Button {
                        historyRudiment = rudiment
                    } label: {
                        Label(String(localized: "기록"), systemImage: "chart.xyaxis.line")
                            .font(.subheadline)
                    }
                    .buttonStyle(.borderless)
                }
                StarsView(stars: stats.bestStars ?? 0, size: 16)
            }
            HStack(spacing: 10) {
                Button {
                    controller.startChallenge(bpm: ladder)
                } label: {
                    Label(String(localized: "사다리 \(ladder) BPM"), systemImage: "stairs")
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    controller.startChallenge()
                } label: {
                    Text(String(localized: "지금 템포 (\(controller.bpm))"))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            // Records once there are some; until then, what a challenge is.
            if hasRecord {
                HStack(spacing: 16) {
                    record(String(localized: "최고 점수"), stats.currentBestScore.map(String.init) ?? "–")
                    record(String(localized: "최고 정확도"), stats.bestAccuracy.map { "\(Int(($0 * 100).rounded()))%" } ?? "–")
                    record(String(localized: "클리어 BPM"), stats.ladderBPM.map(String.init) ?? "–")
                }
            } else {
                Text(controller.settings.challengeInput == .microphone
                     ? String(localized: "\(PracticeController.challengeBeats)박 동안 실제 연습 패드를 치면 마이크로 타이밍을 채점해요. 스피커보다 이어폰을 쓰면 더 정확해요.")
                     : String(localized: "\(PracticeController.challengeBeats)박 동안 패드로 따라 치면 타이밍과 손 순서를 채점해요. 정확도 \(percentText(ScoreKeeper.ladderPassAccuracy)) 이상이면 다음 템포가 열려요."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            // Side by side while both fit; at large text sizes the song stages link goes under the menu
            // instead of being cut short.
            ViewThatFits(in: .horizontal) {
                HStack {
                    inputMenu
                    Spacer(minLength: 8)
                    songStagesLink.fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) {
                    inputMenu
                    songStagesLink
                }
            }
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
    }

    private var inputMenu: some View {
        Picker(String(localized: "입력"), selection: Binding(get: { controller.settings.challengeInput },
                                                        set: { controller.settings.challengeInput = $0 })) {
            ForEach(ChallengeInput.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        // Longer names ("Bildschirm-Pads") wrapped inside the menu's button.
        .fixedSize()
    }

    private var songStagesLink: some View {
        Button(action: openSongStage) {
            Label(String(localized: "곡 스테이지"), systemImage: "gamecontroller.fill")
                .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .accessibilityIdentifier("practice-song-stages")
    }

    private func record(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.subheadline.monospacedDigit().weight(.semibold))
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Transport

struct TransportBar: View {
    @Environment(PracticeController.self) private var controller
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    var large: Bool

    /// A landscape phone: keep the bar thin so the content keeps its height.
    private var short: Bool { verticalSizeClass == .compact }

    var body: some View {
        @Bindable var controller = controller
        // The side readouts take whatever width the buttons leave: fixed minimum widths made the bar
        // wider than an iPhone screen, which pushed the whole practice screen off both edges.
        HStack(spacing: large ? 24 : 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(formatClock(controller.sessionSeconds))
                    .font(.headline.monospacedDigit())
                Text(String(localized: "이번 세션"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                controller.flipped.toggle()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.title3.weight(.semibold))
                    .frame(width: large ? 48 : 44, height: large ? 48 : 44)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .tint(controller.flipped ? Hand.left.color : .secondary)
            .accessibilityLabel(controller.flipped ? String(localized: "왼손 리드") : String(localized: "오른손 리드"))
            .keyboardShortcut("f", modifiers: .command)

            Button {
                controller.togglePlay()
            } label: {
                Image(systemName: controller.isPlaying ? "stop.fill" : "play.fill")
                    .font(.system(size: large ? 34 : (short ? 20 : 26), weight: .bold))
                    .frame(width: large ? 84 : (short ? 44 : 60), height: large ? 84 : (short ? 44 : 60))
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.circle)
            .accessibilityLabel(controller.isPlaying ? String(localized: "정지") : String(localized: "재생"))
            .keyboardShortcut(.space, modifiers: [])

            Button {
                controller.settings.metronomeOn.toggle()
            } label: {
                Image(systemName: controller.settings.metronomeOn ? "metronome.fill" : "metronome")
                    .font(.title3.weight(.semibold))
                    .frame(width: large ? 48 : 44, height: large ? 48 : 44)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .tint(controller.settings.metronomeOn ? .accentColor : .secondary)
            .accessibilityLabel(String(localized: "메트로놈"))

            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Int(controller.playback.bpm > 0 && controller.isPlaying ? controller.playback.bpm : Double(controller.bpm)))")
                    .font(.headline.monospacedDigit())
                Text(String(localized: "재생 BPM"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, large ? 32 : 16)
        .padding(.vertical, short ? 4 : 10)
        .background(.bar)
        // Here rather than on the practice screen, so the pedals also work in a routine.
        .background {
            PedalKeys(isActive: controller.settings.pedal.enabled && controller.gameMode == nil) { left in
                controller.perform(left ? controller.settings.pedal.left : controller.settings.pedal.right)
            }
        }
    }
}

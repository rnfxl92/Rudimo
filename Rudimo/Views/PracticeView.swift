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

    /// The roomy layout needs the width, not just a regular size class: next to an open sidebar on an
    /// iPad mini or an unfolded phone the detail column is about as narrow as a phone screen.
    private var isRegular: Bool { horizontalSizeClass == .regular && width >= Self.wideLayoutWidth }
    static let wideLayoutWidth: CGFloat = 640
    /// Tempo and quick options share a row only when each half still fits the five tempo buttons; next
    /// to the sidebar on a portrait iPad (about 700 pt) they wrapped "TAP" and "+5" letter by letter.
    private var panelsSideBySide: Bool { isRegular && width >= Self.sideBySidePanelsWidth }
    static let sideBySidePanelsWidth: CGFloat = 860
    private var inChallenge: Bool { controller.gameMode == .challenge }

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
            TransportBar(large: isRegular)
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

    /// Practice (and the challenge entry) when no challenge is running.
    private func practice(_ rudiment: Rudiment) -> some View {
        ScrollView {
            VStack(spacing: isRegular ? 24 : 16) {
                header(rudiment)
                notationCard(rudiment)
                if panelsSideBySide {
                    HStack(alignment: .top, spacing: 24) {
                        TempoPanel(large: true)
                            .frame(maxWidth: .infinity)
                        QuickOptionsPanel(showOptions: $showOptions)
                            .frame(maxWidth: .infinity)
                    }
                    ChallengeCard(rudiment: rudiment, historyRudiment: $historyRudiment, openSongStage: openSongStage)
                } else if isRegular {
                    TempoPanel(large: true)
                    QuickOptionsPanel(showOptions: $showOptions)
                    ChallengeCard(rudiment: rudiment, historyRudiment: $historyRudiment, openSongStage: openSongStage)
                } else {
                    ChallengeCard(rudiment: rudiment, historyRudiment: $historyRudiment, openSongStage: openSongStage)
                    TempoPanel(large: false)
                    QuickOptionsPanel(showOptions: $showOptions)
                }
            }
            .padding(isRegular ? 28 : 16)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
    }
    private func header(_ rudiment: Rudiment) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Label(rudiment.category.title, systemImage: rudiment.category.symbol)
                if let number = rudiment.number {
                    Text("PAS #\(number)")
                }
                Text(String(localized: "\(rudiment.beats)박 반복"))
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Text(rudiment.name)
                .font(isRegular ? .largeTitle.bold() : .title2.bold())
                .multilineTextAlignment(.center)

            if controller.settings.random.enabled {
                HStack(spacing: 6) {
                    Image(systemName: "shuffle")
                    if let next = controller.nextRudiment, controller.isPlaying {
                        Text(String(localized: "다음: \(next.name)"))
                    } else {
                        Text(String(localized: "랜덤 모드 · \(controller.settings.random.everyCycles)회마다 변경"))
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.tint)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func notationCard(_ rudiment: Rudiment) -> some View {
        let playback = controller.playback
        let bar = playback.bar
        let isThisRudiment = playback.rudimentID == rudiment.id && bar != nil && bar?.isCountIn == false
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                if controller.flipped {
                    Label(String(localized: "왼손 리드"), systemImage: "arrow.left.arrow.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Hand.left.color)
                }
                if controller.settings.handMode != .both {
                    Label(controller.settings.handMode.title, systemImage: "hand.raised")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                if bar?.isGap == true {
                    Label(String(localized: "혼자 유지"), systemImage: "speaker.slash")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                }
                Spacer()
                if controller.isPlaying {
                    Text(String(localized: "반복 \(playback.cycle + 1)"))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            NotationStylePicker()
            RudimentNotation(rudiment: rudiment, playheadTick: isThisRudiment ? playback.tick : nil, large: isRegular)
        }
        .padding(isRegular ? 24 : 16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
        .overlay(alignment: controller.settings.notationStyle == .highway ? .topTrailing : .center) {
            if let bar, bar.isCountIn {
                let remaining = bar.ticks / Timing.ticksPerBeat - Int(playback.tick) / Timing.ticksPerBeat
                let highway = controller.settings.notationStyle == .highway
                // On the highway the notes are already approaching: keep the count small and out of the way.
                Text("\(remaining)")
                    .font(.system(size: highway ? 44 : (isRegular ? 120 : 80), weight: .heavy, design: .rounded))
                    .foregroundStyle(.tint)
                    .padding(highway ? 16 : 0)
                    .frame(maxWidth: highway ? nil : .infinity, maxHeight: highway ? nil : .infinity)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                    .padding(highway ? 12 : 0)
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

struct QuickOptionsPanel: View {
    @Environment(PracticeController.self) private var controller
    @Binding var showOptions: Bool

    var body: some View {
        @Bindable var controller = controller
        VStack(spacing: 12) {
            Picker(String(localized: "손"), selection: $controller.settings.handMode) {
                ForEach(HandMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            HStack {
                Label(String(localized: "반주"), systemImage: "music.note.house")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Picker(String(localized: "반주"), selection: $controller.settings.groove) {
                    ForEach(GrooveStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                toggleTile(String(localized: "메트로놈"), systemImage: "metronome", isOn: $controller.settings.metronomeOn)
                toggleTile(String(localized: "드럼 소리"), systemImage: "speaker.wave.2", isOn: $controller.settings.drumSoundOn)
                toggleTile(String(localized: "가속 모드"), systemImage: "speedometer", isOn: $controller.settings.accel.enabled)
                toggleTile(String(localized: "랜덤"), systemImage: "shuffle", isOn: $controller.settings.random.enabled)
                toggleTile(String(localized: "자동 좌우 전환"), systemImage: "arrow.left.arrow.right.circle",
                           isOn: Binding(get: { controller.settings.autoFlipEvery > 0 },
                                         set: { controller.settings.autoFlipEvery = $0 ? 4 : 0 }))
                toggleTile(String(localized: "카운트인"), systemImage: "4.circle",
                           isOn: Binding(get: { controller.settings.countInBeats > 0 },
                                         set: { controller.settings.countInBeats = $0 ? 4 : 0 }))
                toggleTile(String(localized: "갭 클릭"), systemImage: "speaker.slash",
                           isOn: $controller.settings.gapClick.enabled)
            }

            Button {
                showOptions = true
            } label: {
                Label(String(localized: "모든 연습 옵션"), systemImage: "slider.horizontal.3")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
    }

    private func toggleTile(_ title: String, systemImage: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 40)
        }
        .buttonStyle(.bordered)
        .tint(isOn.wrappedValue ? .accentColor : .secondary)
        .accessibilityValue(isOn.wrappedValue ? String(localized: "켜짐") : String(localized: "꺼짐"))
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
            Picker(String(localized: "입력"), selection: Binding(get: { controller.settings.challengeInput },
                                            set: { controller.settings.challengeInput = $0 })) {
                ForEach(ChallengeInput.allCases) { input in
                    Label(input.title, systemImage: input == .microphone ? "mic" : "hand.tap").tag(input)
                }
            }
            .pickerStyle(.segmented)
            HStack(spacing: 16) {
                record(String(localized: "최고 점수"), stats.currentBestScore.map(String.init) ?? "–")
                record(String(localized: "최고 정확도"), stats.bestAccuracy.map { "\(Int(($0 * 100).rounded()))%" } ?? "–")
                record(String(localized: "클리어 BPM"), stats.ladderBPM.map(String.init) ?? "–")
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
            Text(controller.settings.challengeInput == .microphone
                 ? String(localized: "\(PracticeController.challengeBeats)박 동안 실제 연습 패드를 치면 마이크로 타이밍을 채점해요. 스피커보다 이어폰을 쓰면 더 정확해요.")
                 : String(localized: "\(PracticeController.challengeBeats)박 동안 패드로 따라 치면 타이밍과 손 순서를 채점해요. 정확도 \(percentText(ScoreKeeper.ladderPassAccuracy)) 이상이면 다음 템포가 열려요."))
                .font(.caption)
                .foregroundStyle(.secondary)
            Button(action: openSongStage) {
                Label(String(localized: "곡 스테이지"), systemImage: "music.note.list")
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("practice-song-stages")
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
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

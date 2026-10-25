import SwiftUI
import RudimoAudio

struct SettingsView: View {
    @Environment(PracticeController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    /// When opened from the practice screen, hide app-level sections.
    var practiceOnly = false
    @State private var showCalibration = false
    @State private var notificationsDenied = false

    var body: some View {
        @Bindable var controller = controller
        NavigationStack {
            Form {
                Section(String(localized: "사운드")) {
                    Toggle(String(localized: "드럼 가이드 소리"), isOn: $controller.settings.drumSoundOn)
                    LabeledSlider(title: String(localized: "드럼 볼륨"), value: $controller.settings.drumVolume)
                        .disabled(!controller.settings.drumSoundOn)
                    Toggle(String(localized: "메트로놈"), isOn: $controller.settings.metronomeOn)
                    Picker(String(localized: "메트로놈 소리"), selection: $controller.settings.metronomeSound) {
                        ForEach(MetronomeSound.allCases) { Text($0.title).tag($0) }
                    }
                    LabeledSlider(title: String(localized: "메트로놈 볼륨"), value: $controller.settings.metronomeVolume)
                    NavigationLink {
                        ClickAccentsEditor(accents: $controller.settings.clickAccents)
                    } label: {
                        LabeledContent(String(localized: "박 강세"),
                                       value: ClickAccentsEditor.barTitle(controller.settings.clickAccents.barBeats))
                    }
                    Picker(String(localized: "서브디비전"), selection: $controller.settings.subdivision) {
                        ForEach(Subdivision.allCases) { Text($0.title).tag($0) }
                    }
                }

                Section {
                    Picker(String(localized: "반주 스타일"), selection: $controller.settings.groove) {
                        ForEach(GrooveStyle.allCases) { Text($0.title).tag($0) }
                    }
                    LabeledSlider(title: String(localized: "반주 볼륨"), value: $controller.settings.backingVolume)
                        .disabled(controller.settings.groove == .off)
                } header: {
                    Text(String(localized: "반주"))
                } footer: {
                    Text(String(localized: "킥 · 하이햇 · 베이스 반주가 템포에 맞춰 함께 나옵니다. 셔플과 힙합은 스윙 리듬이에요."))
                }

                Section {
                    Picker(String(localized: "손 모드"), selection: $controller.settings.handMode) {
                        ForEach(HandMode.allCases) { Text($0.title).tag($0) }
                    }
                    Stepper(value: $controller.settings.autoFlipEvery, in: 0...32) {
                        LabeledContent(String(localized: "자동 좌우 전환"),
                                       value: controller.settings.autoFlipEvery == 0 ? String(localized: "끔") : String(localized: "\(controller.settings.autoFlipEvery)회마다"))
                    }
                    Stepper(value: $controller.settings.countInBeats, in: 0...8) {
                        LabeledContent(String(localized: "카운트인"),
                                       value: controller.settings.countInBeats == 0 ? String(localized: "끔") : String(localized: "\(controller.settings.countInBeats)박"))
                    }
                } header: {
                    Text(String(localized: "손 · 시작"))
                } footer: {
                    Text(String(localized: "손 모드를 '오른손만'으로 두면 앱은 오른손 소리만 들려줍니다. 왼손은 직접 채워 넣으며 연습하세요."))
                }

                Section {
                    Toggle(String(localized: "갭 클릭"), isOn: $controller.settings.gapClick.enabled)
                    if controller.settings.gapClick.enabled {
                        Stepper(value: $controller.settings.gapClick.playCycles, in: 1...16) {
                            LabeledContent(String(localized: "소리 들리는 반복"), value: String(localized: "\(controller.settings.gapClick.playCycles)회"))
                        }
                        Stepper(value: $controller.settings.gapClick.muteCycles, in: 1...16) {
                            LabeledContent(String(localized: "무음 반복"), value: String(localized: "\(controller.settings.gapClick.muteCycles)회"))
                        }
                        Toggle(String(localized: "무음 구간에 가이드 소리도 끄기"), isOn: $controller.settings.gapClick.mutesGuide)
                    }
                } header: {
                    Text(String(localized: "갭 클릭"))
                } footer: {
                    Text(String(localized: "메트로놈과 반주를 일정 반복 동안 꺼서, 혼자서도 템포를 유지하는지 확인해요. 챌린지에서 켜면 무음 구간도 채점돼요."))
                }

                Section {
                    Toggle(String(localized: "가속 모드"), isOn: $controller.settings.accel.enabled)
                    if controller.settings.accel.enabled {
                        Picker(String(localized: "방식"), selection: $controller.settings.accel.mode) {
                            ForEach(AccelMode.allCases) { Text($0.title).tag($0) }
                        }
                        Stepper(value: $controller.settings.accel.startBPM, in: 20...240) {
                            LabeledContent(String(localized: "시작 BPM"), value: "\(controller.settings.accel.startBPM)")
                        }
                        if controller.settings.accel.mode != .free {
                            Stepper(value: $controller.settings.accel.targetBPM, in: 20...240) {
                                LabeledContent(String(localized: "목표 BPM"), value: "\(controller.settings.accel.targetBPM)")
                            }
                        }
                        Stepper(value: $controller.settings.accel.stepBPM, in: 1...20) {
                            LabeledContent(String(localized: "변화량"), value: "\(controller.settings.accel.stepBPM) BPM")
                        }
                        Stepper(value: $controller.settings.accel.everyCycles, in: 1...64) {
                            LabeledContent(String(localized: "간격"), value: String(localized: "\(controller.settings.accel.everyCycles)회 반복마다"))
                        }
                    }
                } header: {
                    Text(String(localized: "가속 (스피드 빌더)"))
                } footer: {
                    Text(String(localized: "시작 BPM에서 출발해 정해진 반복 횟수마다 템포를 바꿉니다. '왕복'은 목표에 닿으면 다시 시작 BPM으로 내려옵니다."))
                }

                Section {
                    Toggle(String(localized: "랜덤 루디먼트"), isOn: $controller.settings.random.enabled)
                    if controller.settings.random.enabled {
                        Stepper(value: $controller.settings.random.everyCycles, in: 1...64) {
                            LabeledContent(String(localized: "변경 간격"), value: String(localized: "\(controller.settings.random.everyCycles)회 반복마다"))
                        }
                        ForEach(RudimentCategory.allCases) { category in
                            Toggle(category.title, isOn: Binding(
                                get: { controller.settings.random.categories.contains(category) },
                                set: { isOn in
                                    if isOn {
                                        controller.settings.random.categories.insert(category)
                                    } else {
                                        controller.settings.random.categories.remove(category)
                                    }
                                }))
                        }
                        LabeledContent(String(localized: "대상 루디먼트"), value: String(localized: "\(controller.randomPool.count)개"))
                    }
                } header: {
                    Text(String(localized: "랜덤 생성기"))
                }

                Section {
                    Picker(String(localized: "입력"), selection: $controller.settings.challengeInput) {
                        ForEach(ChallengeInput.allCases) { Text($0.title).tag($0) }
                    }
                    LabeledSlider(title: String(localized: "화면 패드 지연 보정"), value: $controller.settings.inputOffsetMs,
                                  unit: .milliseconds)
                    Button(String(localized: "자동 측정")) { showCalibration = true }
                } header: {
                    Text(String(localized: "챌린지 판정"))
                } footer: {
                    Text(String(localized: "판정이 계속 '느림'으로 나오면 값을 올리고, '빠름'으로 나오면 내리세요. 블루투스 이어폰을 쓰면 꼭 자동 측정을 해 주세요."))
                }

                Section {
                    Toggle(String(localized: "게임 효과음"), isOn: $controller.settings.gameSounds)
                } footer: {
                    Text(String(localized: "챌린지에서 화면 패드를 칠 때 타격음을 내고, 결과 화면의 등급 · 별 · 레벨 업에 효과음을 붙여요."))
                }

                Section {
                    Toggle(String(localized: "페달 모드"), isOn: $controller.settings.pedal.enabled)
                    Picker(String(localized: "왼쪽 페달 (← ↑ Page Up)"), selection: $controller.settings.pedal.left) {
                        ForEach(PedalAction.allCases) { Text($0.title).tag($0) }
                    }
                    .disabled(!controller.settings.pedal.enabled)
                    Picker(String(localized: "오른쪽 페달 (→ ↓ Page Down)"), selection: $controller.settings.pedal.right) {
                        ForEach(PedalAction.allCases) { Text($0.title).tag($0) }
                    }
                    .disabled(!controller.settings.pedal.enabled)
                } header: {
                    Text(String(localized: "페달"))
                } footer: {
                    Text(String(localized: "블루투스 페이지 넘김 페달로 손을 떼지 않고 조작해요. 켜 두면 연습 화면에서 화살표와 Page Up / Down 키를 페달로 써요. 챌린지 중에는 쉬어요."))
                }

                Section {
                    LabeledSlider(title: String(localized: "마이크 감도"), value: $controller.settings.micSensitivity)
                    Toggle(String(localized: "에코 제거 (스피커 사용 시)"), isOn: $controller.settings.micEchoCancellation)
                    LabeledSlider(title: String(localized: "마이크 지연 보정"), value: $controller.settings.micOffsetMs,
                                  unit: .milliseconds)
                } header: {
                    Text(String(localized: "마이크 판정"))
                } footer: {
                    Text(String(localized: "실제 연습 패드나 스네어를 치면 마이크가 타격 순간을 감지해 채점해요. 손은 구분하지 않아요. 주변 소리를 타격으로 잡으면 감도를 낮추고, 약한 타격을 놓치면 올리세요. 이어폰을 쓰면 앱 소리가 마이크에 들어가지 않아 더 정확해요."))
                }

                if !practiceOnly {
                    Section {
                        Toggle(String(localized: "매일 연습 알림"), isOn: Binding(
                            get: { controller.settings.reminderEnabled },
                            set: { isOn in
                                if isOn {
                                    Task {
                                        let granted = await PracticeReminder.enable()
                                        notificationsDenied = !granted
                                        controller.settings.reminderEnabled = granted
                                    }
                                } else {
                                    controller.settings.reminderEnabled = false
                                }
                            }))
                        if controller.settings.reminderEnabled {
                            DatePicker(String(localized: "알림 시간"), selection: Binding(
                                get: {
                                    Calendar.current.date(bySettingHour: controller.settings.reminderHour,
                                                          minute: controller.settings.reminderMinute,
                                                          second: 0, of: Date()) ?? Date()
                                },
                                set: { date in
                                    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                                    controller.settings.reminderHour = parts.hour ?? 19
                                    controller.settings.reminderMinute = parts.minute ?? 0
                                }), displayedComponents: .hourAndMinute)
                        }
                    } header: {
                        Text(String(localized: "연습 알림"))
                    } footer: {
                        Text(notificationsDenied
                             ? String(localized: "알림이 꺼져 있어요. 설정 앱 > Rudimo > 알림에서 허용해 주세요.")
                             : String(localized: "정한 시간에 오늘의 챌린지와 연속 기록을 알려줘요. 그날 이미 연습했다면 알리지 않아요."))
                    }
                    .task { notificationsDenied = await PracticeReminder.authorizationDenied() }
                }

                Section {
                    Toggle(String(localized: "박자 깜빡임"), isOn: $controller.settings.visualBlink)
                    Toggle(String(localized: "연습 중 화면 켜두기"), isOn: $controller.settings.keepScreenOn)
                    Stepper(value: $controller.settings.postureReminderMinutes, in: 0...60, step: 5) {
                        LabeledContent(String(localized: "자세 알림"),
                                       value: controller.settings.postureReminderMinutes == 0 ? String(localized: "끔") : String(localized: "\(controller.settings.postureReminderMinutes)분마다"))
                    }
                    if controller.settings.postureReminderMinutes > 0 {
                        Toggle(String(localized: "알림 때 진동"), isOn: $controller.settings.postureReminderSound)
                    }
                } header: {
                    Text(String(localized: "화면 · 세션"))
                }

                if !practiceOnly {
                    Section(String(localized: "정보")) {
                        NavigationLink(String(localized: "기호 설명")) { LegendView() }
                        NavigationLink(String(localized: "연습 기록")) { StatsContent() }
                        // App Review requires the privacy policy to be reachable inside the app too.
                        Link(String(localized: "개인정보처리방침"), destination: AppLinks.privacyPolicy)
                        Link(String(localized: "지원"), destination: AppLinks.support)
                        LabeledContent(String(localized: "버전"), value: Bundle.main.appVersion)
                    }
                }
            }
            .navigationTitle(practiceOnly ? String(localized: "연습 옵션") : String(localized: "설정"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "완료")) { dismiss() }
                }
            }
        }
        .presentationDetents(practiceOnly ? [.medium, .large] : [.large])
        .sheet(isPresented: $showCalibration) {
            CalibrationView()
        }
    }
}

private struct LabeledSlider: View {
    enum Unit {
        /// 0…1 shown as a percentage.
        case percent
        /// Latency offset, -200…300 ms in 5 ms steps.
        case milliseconds
    }

    let title: String
    @Binding var value: Double
    var unit = Unit.percent

    private var text: String {
        switch unit {
        case .percent: "\(Int((value * 100).rounded()))%"
        case .milliseconds: "\(Int(value))ms"
        }
    }

    /// VoiceOver reads "ms" letter by letter, so the spoken value spells the unit out.
    private var spokenText: String {
        switch unit {
        case .percent: text
        case .milliseconds: String(localized: "\(Int(value))밀리초")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // The slider carries the title and value for VoiceOver; this row would only repeat them.
            LabeledContent(title, value: text)
                .accessibilityHidden(true)
            slider
                .accessibilityLabel(title)
                .accessibilityValue(spokenText)
        }
    }

    @ViewBuilder
    private var slider: some View {
        switch unit {
        case .percent: Slider(value: $value, in: 0...1) { Text(title) }
        case .milliseconds: Slider(value: $value, in: -200...300, step: 5) { Text(title) }
        }
    }
}

extension Bundle {
    var appVersion: String {
        let version = infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

/// Pages hosted from the public rudimo-site repository; the same URLs are in the App Store metadata.
enum AppLinks {
    static let support = URL(string: "https://rnfxl92.github.io/rudimo-site/")!
    static let privacyPolicy = URL(string: "https://rnfxl92.github.io/rudimo-site/privacy.html")!
}

// MARK: - Legend

struct LegendView: View {
    @Environment(PracticeController.self) private var controller

    var body: some View {
        List {
            Section {
                legendRow(Stroke(tick: 0, hand: .right), String(localized: "오른손 스트로크 (파란색)"))
                legendRow(Stroke(tick: 0, hand: .left), String(localized: "왼손 스트로크 (주황색)"))
            } header: {
                Text(String(localized: "손"))
            } footer: {
                Text(String(localized: "기호를 누르면 소리를 들을 수 있어요."))
            }
            Section(String(localized: "표현")) {
                legendRow(Stroke(tick: 0, hand: .right, accent: true), String(localized: "악센트: 더 크게, 높은 스틱 높이에서"))
                legendRow(Stroke(tick: 0, hand: .right, ornament: .flam), String(localized: "플램: 반대 손 장식음 1개가 바로 앞에 붙습니다"))
                legendRow(Stroke(tick: 0, hand: .right, ornament: .drag), String(localized: "드래그: 반대 손 장식음 2개(더블)가 앞에 붙습니다"))
                legendRow(Stroke(tick: 0, hand: .right, ornament: .buzz), String(localized: "버즈(멀티 바운스): 스틱을 눌러 여러 번 튀깁니다"))
            }
            Section(String(localized: "연습 기능")) {
                Label(String(localized: "좌우 전환: R과 L을 바꿔 반대 손 리드로 연습합니다"), systemImage: "arrow.left.arrow.right")
                Label(String(localized: "손 모드: 한 손 소리만 들으며 다른 손을 직접 채웁니다"), systemImage: "hand.raised")
                Label(String(localized: "가속 모드: 반복 횟수마다 템포를 자동으로 올리거나 내립니다"), systemImage: "speedometer")
                Label(String(localized: "랜덤: 선택한 분류에서 루디먼트를 무작위로 바꿔 줍니다"), systemImage: "shuffle")
                Label(String(localized: "반주: 록 · 펑크 · 셔플 · 힙합 · 마칭 그루브에 맞춰 연습합니다"), systemImage: "music.note.house")
                Label(String(localized: "갭 클릭: 메트로놈이 잠시 꺼져도 템포를 유지하는 연습"), systemImage: "speaker.slash")
                Label(String(localized: "하이웨이: R/L 두 줄로 노트가 내려오는 리듬게임 화면"), systemImage: "road.lanes")
                Label(String(localized: "루틴: 여러 루디먼트를 정해진 반복·템포로 이어서 연습"), systemImage: "list.bullet.rectangle")
            }
            Section(String(localized: "챌린지")) {
                Label(String(localized: "패드 왼쪽은 왼손, 오른쪽은 오른손입니다. 타이밍과 손 순서를 모두 채점해요"), systemImage: "gamecontroller")
                LabeledContent("Perfect · Good · OK", value: "±35 · ±75 · ±130ms")
                Label(String(localized: "별: 정확도 \(percentText(0.65)) ★ · \(percentText(0.85)) ★★ · \(percentText(0.95)) ★★★"), systemImage: "star")
                Label(String(localized: "사다리: 정확도 \(percentText(ScoreKeeper.ladderPassAccuracy)) 이상이면 +\(PracticeController.ladderStep) BPM 단계가 열립니다"), systemImage: "stairs")
                Label(String(localized: "마이크 입력: 실제 패드 타격을 감지해 타이밍만 채점해요 (손 구분 없음)"), systemImage: "mic")
            }
            Section {
                LabeledContent(String(localized: "재생 / 정지"), value: "Space")
                LabeledContent(String(localized: "템포 ±1"), value: "⌘↑ / ⌘↓")
                LabeledContent(String(localized: "템포 ±5"), value: "⇧⌘↑ / ⇧⌘↓")
                LabeledContent(String(localized: "탭 템포"), value: "⌘T")
                LabeledContent(String(localized: "좌우 전환"), value: "⌘F")
                LabeledContent(String(localized: "챌린지 패드"), value: String(localized: "F · D (왼손) / J · K (오른손)"))
                LabeledContent(String(localized: "페달 모드"), value: "← ↑ Page Up / → ↓ Page Down")
            } header: {
                Text(String(localized: "키보드 단축키"))
            } footer: {
                Text(String(localized: "iPhone과 iPad에 연결한 키보드나 페달에서 쓸 수 있어요. 페달 동작은 설정에서 고를 수 있어요."))
            }
        }
        .navigationTitle(String(localized: "기호 설명"))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Tapping a symbol plays it, so a beginner hears what a flam or a drag sounds like.
    private func legendRow(_ stroke: Stroke, _ text: String) -> some View {
        Button {
            controller.previewStroke(stroke)
        } label: {
            HStack(spacing: 16) {
                StrokeGlyph(stroke: stroke, size: 28)
                    .frame(width: 64)
                // Color.primary, not .primary: inside a button the hierarchical style resolves to the tint.
                Text(text)
                    .foregroundStyle(Color.primary)
                Spacer(minLength: 0)
                Image(systemName: "speaker.wave.2")
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityHint(String(localized: "누르면 소리를 들려줘요"))
    }
}

// MARK: - Stats

struct StatsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            StatsContent()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(String(localized: "완료")) { dismiss() }
                    }
                }
        }
    }
}

struct StatsContent: View {
    @Environment(UserLibrary.self) private var library
    @State private var confirmReset = false

    var body: some View {
        let practiced = library.allRudiments
            .map { ($0, library.stats(for: $0.id)) }
            .filter { $0.1.practiceSeconds > 0 }
            .sorted { $0.1.practiceSeconds > $1.1.practiceSeconds }
        List {
            Section {
                LabeledContent(String(localized: "오늘"), value: formatDuration(library.todaySeconds))
                LabeledContent(String(localized: "연속 연습"), value: String(localized: "\(library.streakDays)일"))
                LabeledContent(String(localized: "전체 연습 시간"), value: formatDuration(library.totalSeconds))
            }
            Section(String(localized: "최근 7일")) {
                WeekChart(dailySeconds: library.dailySeconds)
                    .frame(height: 120)
                    .padding(.vertical, 8)
            }
            Section(String(localized: "루디먼트별")) {
                if practiced.isEmpty {
                    Text(String(localized: "아직 기록이 없습니다. 재생 버튼을 눌러 연습을 시작하세요."))
                        .foregroundStyle(.secondary)
                }
                ForEach(practiced, id: \.0.id) { rudiment, stats in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(rudiment.displayName)
                            Text(formatDuration(stats.practiceSeconds))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let best = stats.bestBPM {
                            VStack(alignment: .trailing) {
                                Text("\(best)").font(.headline.monospacedDigit())
                                Text(String(localized: "최고 BPM")).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Section {
                Button(String(localized: "연습 시간 초기화"), role: .destructive) { confirmReset = true }
            }
        }
        .navigationTitle(String(localized: "연습 기록"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(String(localized: "모든 연습 시간을 0으로 되돌릴까요? 최고 BPM 기록은 남습니다."),
                            isPresented: $confirmReset, titleVisibility: .visible) {
            Button(String(localized: "초기화"), role: .destructive) { library.resetPracticeTime() }
        }
    }
}

private struct WeekChart: View {
    let dailySeconds: [String: Double]

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let days: [(label: String, seconds: Double)] = (0..<7).reversed().map { offset in
            let date = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
            let label = date.formatted(.dateTime.weekday(.narrow))
            return (label, dailySeconds[UserLibrary.dayKey(date)] ?? 0)
        }
        let maxValue = max(60, days.map(\.seconds).max() ?? 60)
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                VStack(spacing: 4) {
                    Text(day.seconds > 0 ? "\(Int(day.seconds / 60))" : "")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(index == days.count - 1 ? Color.accentColor : Color.accentColor.opacity(0.45))
                        .frame(height: max(2, CGFloat(day.seconds / maxValue) * 80))
                    Text(day.label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(String(localized: "\(day.label) \(Int(day.seconds / 60))분"))
            }
        }
    }
}

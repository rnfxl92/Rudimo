import SwiftUI
import RudimentAudio

struct SettingsView: View {
    @Environment(PracticeController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    /// When opened from the practice screen, hide app-level sections.
    var practiceOnly = false
    @State private var showCalibration = false

    var body: some View {
        @Bindable var controller = controller
        NavigationStack {
            Form {
                Section("사운드") {
                    Toggle("드럼 가이드 소리", isOn: $controller.settings.drumSoundOn)
                    LabeledSlider(title: "드럼 볼륨", value: $controller.settings.drumVolume)
                        .disabled(!controller.settings.drumSoundOn)
                    Toggle("메트로놈", isOn: $controller.settings.metronomeOn)
                    Picker("메트로놈 소리", selection: $controller.settings.metronomeSound) {
                        ForEach(MetronomeSound.allCases) { Text($0.title).tag($0) }
                    }
                    LabeledSlider(title: "메트로놈 볼륨", value: $controller.settings.metronomeVolume)
                    Toggle("첫 박 악센트", isOn: $controller.settings.accentFirstBeat)
                    Toggle("8분음표 서브디비전 클릭", isOn: $controller.settings.subdivisionClicks)
                }

                Section {
                    Picker("반주 스타일", selection: $controller.settings.groove) {
                        ForEach(GrooveStyle.allCases) { Text($0.title).tag($0) }
                    }
                    LabeledSlider(title: "반주 볼륨", value: $controller.settings.backingVolume)
                        .disabled(controller.settings.groove == .off)
                } header: {
                    Text("반주")
                } footer: {
                    Text("킥 · 하이햇 · 베이스 반주가 템포에 맞춰 함께 나옵니다. 셔플과 힙합은 스윙 리듬이에요.")
                }

                Section {
                    Picker("손 모드", selection: $controller.settings.handMode) {
                        ForEach(HandMode.allCases) { Text($0.title).tag($0) }
                    }
                    Stepper(value: $controller.settings.autoFlipEvery, in: 0...32) {
                        LabeledContent("자동 좌우 전환",
                                       value: controller.settings.autoFlipEvery == 0 ? "끔" : "\(controller.settings.autoFlipEvery)회마다")
                    }
                    Stepper(value: $controller.settings.countInBeats, in: 0...8) {
                        LabeledContent("카운트인",
                                       value: controller.settings.countInBeats == 0 ? "끔" : "\(controller.settings.countInBeats)박")
                    }
                } header: {
                    Text("손 · 시작")
                } footer: {
                    Text("손 모드를 '오른손만'으로 두면 앱은 오른손 소리만 들려줍니다. 왼손은 직접 채워 넣으며 연습하세요.")
                }

                Section {
                    Toggle("갭 클릭", isOn: $controller.settings.gapClick.enabled)
                    if controller.settings.gapClick.enabled {
                        Stepper(value: $controller.settings.gapClick.playCycles, in: 1...16) {
                            LabeledContent("소리 들리는 반복", value: "\(controller.settings.gapClick.playCycles)회")
                        }
                        Stepper(value: $controller.settings.gapClick.muteCycles, in: 1...16) {
                            LabeledContent("무음 반복", value: "\(controller.settings.gapClick.muteCycles)회")
                        }
                        Toggle("무음 구간에 가이드 소리도 끄기", isOn: $controller.settings.gapClick.mutesGuide)
                    }
                } header: {
                    Text("갭 클릭")
                } footer: {
                    Text("메트로놈과 반주를 일정 반복 동안 꺼서, 혼자서도 템포를 유지하는지 확인해요. 챌린지에서 켜면 무음 구간도 채점돼요.")
                }

                Section {
                    Toggle("가속 모드", isOn: $controller.settings.accel.enabled)
                    if controller.settings.accel.enabled {
                        Picker("방식", selection: $controller.settings.accel.mode) {
                            ForEach(AccelMode.allCases) { Text($0.title).tag($0) }
                        }
                        Stepper(value: $controller.settings.accel.startBPM, in: 20...240) {
                            LabeledContent("시작 BPM", value: "\(controller.settings.accel.startBPM)")
                        }
                        if controller.settings.accel.mode != .free {
                            Stepper(value: $controller.settings.accel.targetBPM, in: 20...240) {
                                LabeledContent("목표 BPM", value: "\(controller.settings.accel.targetBPM)")
                            }
                        }
                        Stepper(value: $controller.settings.accel.stepBPM, in: 1...20) {
                            LabeledContent("변화량", value: "\(controller.settings.accel.stepBPM) BPM")
                        }
                        Stepper(value: $controller.settings.accel.everyCycles, in: 1...64) {
                            LabeledContent("간격", value: "\(controller.settings.accel.everyCycles)회 반복마다")
                        }
                    }
                } header: {
                    Text("가속 (스피드 빌더)")
                } footer: {
                    Text("시작 BPM에서 출발해 정해진 반복 횟수마다 템포를 바꿉니다. '왕복'은 목표에 닿으면 다시 시작 BPM으로 내려옵니다.")
                }

                Section {
                    Toggle("랜덤 루디먼트", isOn: $controller.settings.random.enabled)
                    if controller.settings.random.enabled {
                        Stepper(value: $controller.settings.random.everyCycles, in: 1...64) {
                            LabeledContent("변경 간격", value: "\(controller.settings.random.everyCycles)회 반복마다")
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
                        LabeledContent("대상 루디먼트", value: "\(controller.randomPool.count)개")
                    }
                } header: {
                    Text("랜덤 생성기")
                }

                Section {
                    Picker("입력", selection: $controller.settings.challengeInput) {
                        ForEach(ChallengeInput.allCases) { Text($0.title).tag($0) }
                    }
                    LabeledContent("화면 패드 지연 보정", value: "\(Int(controller.settings.inputOffsetMs))ms")
                    Slider(value: $controller.settings.inputOffsetMs, in: -200...300, step: 5)
                    Button("자동 측정") { showCalibration = true }
                } header: {
                    Text("챌린지 판정")
                } footer: {
                    Text("판정이 계속 '느림'으로 나오면 값을 올리고, '빠름'으로 나오면 내리세요. 블루투스 이어폰을 쓰면 꼭 자동 측정을 해 주세요.")
                }

                Section {
                    LabeledSlider(title: "마이크 감도", value: $controller.settings.micSensitivity)
                    Toggle("에코 제거 (스피커 사용 시)", isOn: $controller.settings.micEchoCancellation)
                    LabeledContent("마이크 지연 보정", value: "\(Int(controller.settings.micOffsetMs))ms")
                    Slider(value: $controller.settings.micOffsetMs, in: -200...300, step: 5)
                } header: {
                    Text("마이크 판정")
                } footer: {
                    Text("실제 연습 패드나 스네어를 치면 마이크가 타격 순간을 감지해 채점해요. 손은 구분하지 않아요. 주변 소리를 타격으로 잡으면 감도를 낮추고, 약한 타격을 놓치면 올리세요. 이어폰을 쓰면 앱 소리가 마이크에 들어가지 않아 더 정확해요.")
                }

                Section {
                    Toggle("박자 깜빡임", isOn: $controller.settings.visualBlink)
                    Toggle("연습 중 화면 켜두기", isOn: $controller.settings.keepScreenOn)
                    Stepper(value: $controller.settings.postureReminderMinutes, in: 0...60, step: 5) {
                        LabeledContent("자세 알림",
                                       value: controller.settings.postureReminderMinutes == 0 ? "끔" : "\(controller.settings.postureReminderMinutes)분마다")
                    }
                    if controller.settings.postureReminderMinutes > 0 {
                        Toggle("알림 때 진동", isOn: $controller.settings.postureReminderSound)
                    }
                } header: {
                    Text("화면 · 세션")
                }

                if !practiceOnly {
                    Section("정보") {
                        NavigationLink("기호 설명") { LegendView() }
                        NavigationLink("연습 기록") { StatsContent() }
                        LabeledContent("버전", value: Bundle.main.appVersion)
                    }
                }
            }
            .navigationTitle(practiceOnly ? "연습 옵션" : "설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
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
    let title: String
    @Binding var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title, value: "\(Int((value * 100).rounded()))%")
            Slider(value: $value, in: 0...1)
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

// MARK: - Legend

struct LegendView: View {
    var body: some View {
        List {
            Section("손") {
                legendRow(Stroke(tick: 0, hand: .right), "오른손 스트로크 (파란색)")
                legendRow(Stroke(tick: 0, hand: .left), "왼손 스트로크 (주황색)")
            }
            Section("표현") {
                legendRow(Stroke(tick: 0, hand: .right, accent: true), "악센트: 더 크게, 높은 스틱 높이에서")
                legendRow(Stroke(tick: 0, hand: .right, ornament: .flam), "플램: 반대 손 장식음 1개가 바로 앞에 붙습니다")
                legendRow(Stroke(tick: 0, hand: .right, ornament: .drag), "드래그: 반대 손 장식음 2개(더블)가 앞에 붙습니다")
                legendRow(Stroke(tick: 0, hand: .right, ornament: .buzz), "버즈(멀티 바운스): 스틱을 눌러 여러 번 튀깁니다")
            }
            Section("연습 기능") {
                Label("좌우 전환: R과 L을 바꿔 반대 손 리드로 연습합니다", systemImage: "arrow.left.arrow.right")
                Label("손 모드: 한 손 소리만 들으며 다른 손을 직접 채웁니다", systemImage: "hand.raised")
                Label("가속 모드: 반복 횟수마다 템포를 자동으로 올리거나 내립니다", systemImage: "speedometer")
                Label("랜덤: 선택한 분류에서 루디먼트를 무작위로 바꿔 줍니다", systemImage: "shuffle")
                Label("반주: 록 · 펑크 · 셔플 · 힙합 · 마칭 그루브에 맞춰 연습합니다", systemImage: "music.note.house")
                Label("갭 클릭: 메트로놈이 잠시 꺼져도 템포를 유지하는 연습", systemImage: "speaker.slash")
                Label("하이웨이: R/L 두 줄로 노트가 내려오는 리듬게임 화면", systemImage: "road.lanes")
                Label("루틴: 여러 루디먼트를 정해진 반복·템포로 이어서 연습", systemImage: "list.bullet.rectangle")
            }
            Section("챌린지") {
                Label("패드 왼쪽은 왼손, 오른쪽은 오른손입니다. 타이밍과 손 순서를 모두 채점해요", systemImage: "gamecontroller")
                LabeledContent("Perfect · Good · OK", value: "±35 · ±75 · ±130ms")
                Label("별: 정확도 65% ★ · 85% ★★ · 95% ★★★", systemImage: "star")
                Label("사다리: 정확도 90% 이상이면 +5 BPM 단계가 열립니다", systemImage: "stairs")
                Label("마이크 입력: 실제 패드 타격을 감지해 타이밍만 채점해요 (손 구분 없음)", systemImage: "mic")
            }
            Section("키보드 단축키 (iPad)") {
                LabeledContent("재생 / 정지", value: "Space")
                LabeledContent("템포 ±1", value: "⌘↑ / ⌘↓")
                LabeledContent("템포 ±5", value: "⇧⌘↑ / ⇧⌘↓")
                LabeledContent("탭 템포", value: "⌘T")
                LabeledContent("좌우 전환", value: "⌘F")
                LabeledContent("챌린지 패드", value: "F · D (왼손) / J · K (오른손)")
            }
        }
        .navigationTitle("기호 설명")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func legendRow(_ stroke: Stroke, _ text: String) -> some View {
        HStack(spacing: 16) {
            StrokeGlyph(stroke: stroke, size: 28)
                .frame(width: 64)
            Text(text)
        }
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
                        Button("완료") { dismiss() }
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
                LabeledContent("오늘", value: formatDuration(library.todaySeconds))
                LabeledContent("연속 연습", value: "\(library.streakDays)일")
                LabeledContent("전체 연습 시간", value: formatDuration(library.totalSeconds))
            }
            Section("최근 7일") {
                WeekChart(dailySeconds: library.dailySeconds)
                    .frame(height: 120)
                    .padding(.vertical, 8)
            }
            Section("루디먼트별") {
                if practiced.isEmpty {
                    Text("아직 기록이 없습니다. 재생 버튼을 눌러 연습을 시작하세요.")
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
                                Text("최고 BPM").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Section {
                Button("연습 시간 초기화", role: .destructive) { confirmReset = true }
            }
        }
        .navigationTitle("연습 기록")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("모든 연습 시간을 0으로 되돌릴까요? 최고 BPM 기록은 남습니다.",
                            isPresented: $confirmReset, titleVisibility: .visible) {
            Button("초기화", role: .destructive) { library.resetPracticeTime() }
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
                .accessibilityLabel("\(day.label) \(Int(day.seconds / 60))분")
            }
        }
    }
}

import SwiftUI

struct CalibrationView: View {
    @Environment(PracticeController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSize
    @State private var measuredInput: ChallengeInput?
    var touchOnly = false

    private var input: ChallengeInput { touchOnly ? .touch : controller.settings.challengeInput }
    private var measuring: Bool { controller.gameMode == .calibration }

    var body: some View {
        NavigationStack {
            ViewThatFits(in: .vertical) {
                controls
                ScrollView { controls }
            }
            .frame(maxWidth: 560, maxHeight: .infinity, alignment: .top)
            .navigationTitle(touchOnly ? String(localized: "화면 패드 지연 보정") : String(localized: "입력 지연 보정"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "완료")) {
                        if measuring { controller.stop() }
                        dismiss()
                    }
                }
            }
        }
        .background {
            KeyboardPads(isActive: measuring && input == .touch) { hand, time in
                controller.padTap(hand, timestamp: time)
            }.frame(width: 0, height: 0)
        }
        .interactiveDismissDisabled(measuring)
        .onDisappear {
            controller.cancelPendingStart()
            if measuring { controller.stop() }
        }
    }

    private var controls: some View {
        VStack(spacing: 16) {
            if !touchOnly {
                Picker(String(localized: "입력"), selection: Binding(get: { controller.settings.challengeInput },
                                                               set: { controller.settings.challengeInput = $0 })) {
                    ForEach(ChallengeInput.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(measuring)
            }

            Text(input == .microphone
                 ? String(localized: "클릭 소리에 맞춰 연습 패드를 \(PracticeController.calibrationClicks)번 치세요.")
                 : String(localized: "클릭 소리에 맞춰 패드를 \(PracticeController.calibrationClicks)번 두드리세요."))
                .font(.headline)
            Text(String(localized: "기기와 이어폰마다 소리와 터치의 지연이 다릅니다. 측정한 값으로 판정 타이밍을 보정해요."))
                .font(.footnote).foregroundStyle(.secondary)
            measurementStatus
            let height: CGFloat = verticalSize == .compact ? 84 : 160
            if measuring {
                ChallengeInputView(height: height)
            } else if input == .touch {
                TapPads(height: height)
            }
            Button {
                if measuring { controller.stop() }
                else {
                    measuredInput = input
                    controller.startCalibration(input: input)
                }
            } label: {
                Text(measuring ? String(localized: "중지") : String(localized: "측정 시작"))
                    .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("calibration-measure")
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            if touchOnly && !measuring {
                Divider()
                LabeledSlider(title: String(localized: "화면 패드 지연 보정"), value: Binding(
                    get: { controller.settings.inputOffsetMs },
                    set: { measuredInput = nil; controller.settings.inputOffsetMs = $0 }
                ), unit: .milliseconds)
                Text(String(localized: "판정이 계속 '느림'으로 나오면 값을 올리고, '빠름'으로 나오면 내리세요. 블루투스 이어폰을 쓰면 꼭 자동 측정을 해 주세요."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .padding()
    }

    @ViewBuilder private var measurementStatus: some View {
        if measuring {
            ProgressView(value: Double(controller.hud.calibrationTaps), total: Double(PracticeController.calibrationClicks))
            Text("\(controller.hud.calibrationTaps) / \(PracticeController.calibrationClicks)")
                .font(.title.monospacedDigit().bold())
        } else if measuredInput == input, let result = controller.calibrationResult {
            if let offset = result {
                Label(String(localized: "보정값 \(Int(offset))ms 적용됨"), systemImage: "checkmark.circle.fill")
                    .font(.title3.bold()).foregroundStyle(.green)
            } else {
                Label(String(localized: "탭이 너무 적어요. 다시 시도해 주세요."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        } else if !touchOnly {
            Text(String(localized: "현재 보정값: \(Int(controller.settings.activeInputOffsetMs))ms"))
                .foregroundStyle(.secondary)
        }
    }
}

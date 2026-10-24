import SwiftUI
import RudimentAudio

/// The screen while a challenge runs: HUD on top, a tall highway in the middle and the pads right
/// under its lanes, so the eye follows a note straight down to the pad that plays it.
struct ChallengeStageView: View {
    @Environment(PracticeController.self) private var controller
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    let rudiment: Rudiment
    var large = false
    @State private var height: CGFloat = 0

    /// Pads take at most a quarter of the stage so the highway keeps room on short screens
    /// (an unfolded phone is wide but not tall).
    private var padHeight: CGFloat {
        let preferred: CGFloat = large ? 220 : 140
        return height > 0 ? min(preferred, max(90, height * 0.25)) : preferred
    }

    /// Too little height for HUD, highway and pads stacked: a landscape phone, or a short iPad
    /// window that still reports a regular vertical size class.
    private var short: Bool { verticalSizeClass == .compact || (height > 0 && height < 480) }

    var body: some View {
        let hud = controller.hud
        VStack(spacing: large ? 16 : 10) {
            GameHUDView(rudiment: rudiment, large: large, slim: short)
            if short {
                // A landscape phone has no height for pads under the highway: put them beside it.
                // The pads keep the lanes' left/right order.
                HStack(spacing: 12) {
                    highway
                    ChallengeInputView(height: nil)
                        .frame(maxWidth: .infinity)
                }
            } else {
                highway
                ChallengeInputView(height: padHeight)
            }
            if large && !short && hud.input == .touch {
                Text(String(localized: "패드를 두드리거나 키보드 F(왼손) · J(오른손)를 누르세요"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, large ? 28 : 16)
        .padding(.vertical, large ? 16 : 8)
        .frame(maxWidth: 900, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        // A tap on the phone's own glass gets a tick back; a pad heard by the microphone doesn't need one.
        .sensoryFeedback(trigger: hud.judgmentSerial) { _, _ in
            guard hud.input == .touch, let grade = hud.lastJudgment?.grade else { return nil }
            switch grade {
            case .perfect: return .impact(weight: .light, intensity: 0.8)
            case .good, .ok: return .impact(weight: .light, intensity: 0.4)
            case .wrongHand, .miss: return .impact(weight: .heavy, intensity: 0.6)
            }
        }
        .sensoryFeedback(.success, trigger: hud.isFever) { _, fever in fever }
    }
}

extension ChallengeStageView {
    private var highway: some View {
        HighwayView(rudiment: rudiment, large: large, stage: true)
            .overlay { CountdownOverlay(large: large) }
    }
}

/// "3 · 2 · 1" over the highway during the count-in, then "GO!" as the first note arrives.
private struct CountdownOverlay: View {
    @Environment(PracticeController.self) private var controller
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var large: Bool
    @State private var showGo = false

    var body: some View {
        let playback = controller.playback
        let countingIn = playback.bar?.isCountIn == true
        ZStack {
            if countingIn, let bar = playback.bar {
                let remaining = bar.ticks / Timing.ticksPerBeat - Int(playback.tick) / Timing.ticksPerBeat
                Text("\(remaining)")
                    .font(.system(size: large ? 150 : 110, weight: .black, design: .rounded))
                    .foregroundStyle(.tint)
                    .shadow(color: .black.opacity(0.15), radius: 8)
                    .contentTransition(.numericText(countsDown: true))
                    .id(remaining)
                    .transition(reduceMotion ? .opacity : .scale(scale: 1.6).combined(with: .opacity))
            } else if showGo {
                Text(verbatim: "GO!")
                    .font(.system(size: large ? 120 : 88, weight: .black, design: .rounded))
                    .foregroundStyle(Color.orange.gradient)
                    .shadow(color: .orange.opacity(0.4), radius: 12)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3, bounce: 0.4), value: playback.tick)
        .animation(.spring(duration: 0.3, bounce: 0.4), value: showGo)
        .allowsHitTesting(false)
        .onChange(of: countingIn) { wasCountingIn, isCountingIn in
            guard wasCountingIn, !isCountingIn, controller.isPlaying else { return }
            showGo = true
            Task {
                try? await Task.sleep(for: .milliseconds(650))
                showGo = false
            }
        }
    }
}

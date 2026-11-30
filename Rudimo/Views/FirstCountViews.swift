import SwiftUI
import RudimoAudio

struct FirstCountWarmupView: View {
    let step: FirstCountTutorial.PadStep
    let onPad: (Hand) -> Void
    let onStart: () -> Void
    @State private var flash: Hand?
    @State private var strikes = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PixelBandView(beat: 0, lastHand: flash, hitAge: flash == nil ? .infinity : 0, take: 1)
                    .aspectRatio(2.5, contentMode: .fit).clipped()
                Text(String(localized: "패드 익히기")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(step.instruction).font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    pad(.left)
                    pad(.right)
                }
                Text(String(localized: "키보드는 F가 왼손, J가 오른손이에요."))
                    .font(.footnote).foregroundStyle(.secondary)
                Button(action: onStart) {
                    Label(String(localized: "음악 시작"), systemImage: "play.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent).tint(SongPlayfield.mint)
                .foregroundStyle(step == .ready ? .black : .secondary)
                .disabled(step != .ready)
                .accessibilityIdentifier("tutorial-start-music")
            }
            .frame(maxWidth: 540).frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .background {
            KeyboardPads(isActive: true) { hand, _ in press(hand) }.frame(width: 0, height: 0)
        }
        .task(id: strikes) {
            guard flash != nil else { return }
            try? await Task.sleep(for: .milliseconds(140))
            if !Task.isCancelled { flash = nil }
        }
        .onChange(of: step) { _, step in
            if UIAccessibility.isVoiceOverRunning { AccessibilityNotification.Announcement(step.instruction).post() }
        }
    }

    private func pad(_ hand: Hand) -> some View {
        let left = hand == .left
        let color = left ? SongPlayfield.mint : SongPlayfield.apricot
        let target = (left && step == .left) || (!left && step == .right)
        return Button { press(hand) } label: {
            HStack(spacing: 10) {
                if left { Rectangle().frame(width: 16, height: 16) }
                else { Circle().frame(width: 16, height: 16) }
                Text(verbatim: hand.rawValue).font(.system(.largeTitle, design: .monospaced, weight: .black))
            }
            .frame(maxWidth: .infinity, minHeight: 96)
            .foregroundStyle(flash == hand ? .black : color)
            .background(flash == hand ? color : color.opacity(target ? 0.24 : 0.10))
            .overlay { Rectangle().strokeBorder(color.opacity(target ? 1 : 0.35), lineWidth: target ? 3 : 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(left ? String(localized: "왼손") : String(localized: "오른손"))
        .accessibilityIdentifier(left ? "tutorial-pad-left" : "tutorial-pad-right")
    }

    private func press(_ hand: Hand) {
        flash = hand
        strikes += 1
        onPad(hand)
    }
}

struct FirstCountCoachView: View {
    let cue: FirstCountTutorial.Cue

    var body: some View {
        Text(cue.instruction)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6).padding(.horizontal, 10)
            .background(SongPlayfield.mint.opacity(0.13))
            .accessibilityIdentifier("tutorial-coach")
            .onChange(of: cue) { _, cue in
                if UIAccessibility.isVoiceOverRunning { AccessibilityNotification.Announcement(cue.instruction).post() }
            }
    }
}

struct FirstCountResultsView: View {
    let lessons: [FirstCountTutorial.LessonResult]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "첫 연주 결과")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(String(localized: "박자와 손이 맞은 타격 수예요.")).font(.subheadline).foregroundStyle(.secondary)
            ForEach(lessons) { row in
                HStack {
                    Text(row.lesson.title)
                    Spacer()
                    Text(verbatim: "\(row.correct) / \(row.total)")
                        .font(.system(.body, design: .monospaced, weight: .bold))
                        .foregroundStyle(SongPlayfield.mint)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding().background(SongPlayfield.mint.opacity(0.08))
        .accessibilityIdentifier("tutorial-results")
    }
}

import SwiftUI
import RudimoAudio

/// A note and its beat cross the lower judgment line at the same audible song time.
struct SongNoteHighway: View {
    let chart: SongChart
    let elapsed: TimeInterval
    let beat: Double
    let firstVisible: Int
    let playedNotes: Set<Int>
    let strikes: [SongPerformance.Strike]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let panel = Color(red: 0.08, green: 0.11, blue: 0.17)

    var body: some View {
        // Allow for the floating-point round trip from an authored millisecond to a beat index.
        let beatIndex = Int(floor(beat + 1e-9))
        let current = chart.beatMark(beatIndex)
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let field = Field(size: size, beatDuration: chart.initialBeatDuration)
            drawLanes(in: context, field: field)
            drawBeats(in: context, field: field, index: beatIndex, current: current)
            drawReceivers(in: context, field: field)
            drawNotes(in: context, field: field)
            for strike in strikes {
                if let judgment = strike.judgment {
                    drawHit(judgment, strike: strike, in: context, field: field)
                }
            }
        }
        .background(panel)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(beatIndex < 0 ? String(localized: "카운트인") : String(localized: "현재 박"))
        .accessibilityValue(Text(verbatim: current.map { String($0.number) } ?? ""))
        .accessibilityHidden(current == nil)
    }

    struct Field {
        let size: CGSize
        let beatDuration: TimeInterval

        var targetY: CGFloat { size.height - min(62, size.height * 0.12) }
        // Show one to two beats ahead, aiming for 290 points between beats on a portrait phone.
        var visibleBeats: CGFloat { min(2, max(1, targetY / 290)) }
        private var beatSpacing: CGFloat { targetY / visibleBeats }
        var speed: CGFloat { beatSpacing / beatDuration }
        var side: CGFloat { min(96, size.width * 0.28, max(24, beatSpacing * 0.21)) }
        var gutter: CGFloat { min(44, max(28, size.width * 0.085)) }

        // Leave room for the pressed receiver's four-point outline below the judgment line.
        var receiverSide: CGFloat { min(side + 6, max(0, 2 * (size.height - targetY) - 4)) }

        // Limit the marks beside a head to the space left before the beat numbers in a narrow lane.
        var ornamentReach: CGFloat {
            let available = size.width / 4 - gutter / 2 - side / 2 - 3
            return min(side * 0.32, max(0, available))
        }

        func column(_ hand: Hand) -> CGFloat { size.width * (hand == .left ? 0.25 : 0.75) }
        func y(_ secondsToNote: TimeInterval) -> CGFloat { targetY - secondsToNote * speed }

        func impactY(_ secondsToNote: TimeInterval) -> CGFloat {
            max(side / 2, min(targetY + side / 3, y(secondsToNote)))
        }

        /// Keep repeated strokes distinct along the time axis while retaining their full width.
        func noteHeight(at index: Int, in notes: [SongChart.Note]) -> CGFloat {
            let note = notes[index]
            var height = side
            for step in [-1, 1] {
                var other = index + step
                while notes.indices.contains(other) {
                    let neighbor = notes[other]
                    let gap = Double(abs(note.millisecond - neighbor.millisecond)) / 1000 * speed
                    let maxHeight = gap * 0.60
                    if maxHeight >= height { break }
                    if neighbor.stroke.hand == note.stroke.hand {
                        height = max(5, maxHeight)
                        break
                    }
                    other += step
                }
            }
            return height
        }
    }

    private func drawLanes(in context: GraphicsContext, field: Field) {
        let mid = field.size.width / 2
        for hand in [Hand.left, .right] {
            let start = hand == .left ? 0 : mid + field.gutter / 2
            let lane = CGRect(x: start, y: 0, width: mid - field.gutter / 2, height: field.size.height)
            context.fill(Path(lane), with: .color(tint(hand).opacity(0.055)))
            let guide = CGRect(x: field.column(hand).rounded(), y: 0, width: 1, height: field.targetY)
            context.fill(Path(guide), with: .color(tint(hand).opacity(0.27)))
        }
    }

    private func drawBeats(in context: GraphicsContext, field: Field, index: Int, current: SongChart.BeatMark?) {
        let mid = field.size.width / 2
        let fontSize = min(20, max(13, field.side * 0.46))
        let font = Font.system(size: fontSize, weight: .bold, design: .monospaced)
        let chipHeight = fontSize + 8
        var next = max(-4, index + 1)
        while let mark = chart.beatMark(next) {
            let y = field.y(mark.time - elapsed)
            if y < -fontSize { break }
            let tint: Color = mark.isDownbeat ? SongPlayfield.mint : .white
            let line = CGRect(x: 0, y: y.rounded(), width: field.size.width, height: mark.isDownbeat ? 2 : 1)
            context.fill(Path(line), with: .color(tint.opacity(mark.isDownbeat ? 0.40 : 0.22)))
            if field.targetY - y > chipHeight {
                let label = CGRect(x: mid - field.gutter / 2, y: y - fontSize / 2, width: field.gutter, height: fontSize)
                context.fill(Path(label), with: .color(panel))
                context.draw(Text(verbatim: String(mark.number)).font(font).foregroundStyle(tint.opacity(0.88)),
                             at: CGPoint(x: mid, y: y))
            }
            next += 1
        }
        let line = CGRect(x: 0, y: field.targetY.rounded() - 1, width: field.size.width, height: 3)
        context.fill(Path(line), with: .color(.white.opacity(0.82)))
        if let current {
            let chip = CGRect(x: mid - field.gutter / 2, y: field.targetY - chipHeight / 2,
                              width: field.gutter, height: chipHeight)
            context.fill(Path(chip), with: .color(current.isDownbeat ? SongPlayfield.mint : .white.opacity(0.94)))
            context.draw(Text(verbatim: String(current.number)).font(font).foregroundStyle(.black),
                         at: CGPoint(x: mid, y: field.targetY))
        }
    }

    private func drawReceivers(in context: GraphicsContext, field: Field) {
        for hand in [Hand.left, .right] {
            let x = field.column(hand)
            let y = field.targetY
            let pressed = strikes.contains { $0.hand == hand && elapsed - $0.time < 0.12 }
            let receiver = shape(hand, x: x, y: y, side: field.receiverSide)
            context.fill(receiver, with: .color(panel))
            if pressed { context.fill(receiver, with: .color(tint(hand).opacity(0.5))) }
            context.stroke(receiver, with: .color(pressed ? .white : tint(hand)), lineWidth: pressed ? 4 : 2)
            let font = Font.system(size: min(18, field.side * 0.53), weight: .bold, design: .monospaced)
            context.draw(Text(verbatim: hand.rawValue).font(font).foregroundStyle(tint(hand)),
                         at: CGPoint(x: x, y: y))
        }
    }

    private func drawNotes(in context: GraphicsContext, field: Field) {
        for index in firstVisible..<chart.notes.count {
            let note = chart.notes[index]
            let y = field.y(Double(note.millisecond) / 1000 - elapsed)
            if y < -field.side { break }
            if y - field.side / 2 > field.size.height || playedNotes.contains(index) { continue }
            let hand = note.stroke.hand
            let x = field.column(hand)
            let height = field.noteHeight(at: index, in: chart.notes)
            context.fill(shape(hand, x: x, y: y, side: field.side, height: height), with: .color(tint(hand)))
            if note.stroke.accent {
                // Mark the accent beside the head so it cannot cover the next stroke in a roll.
                let accent = CGRect(x: x + field.side / 2 + 3, y: y - 1.5, width: field.ornamentReach, height: 3)
                context.fill(Path(accent), with: .color(.white))
            }
            if note.stroke.ornament == .flam {
                let graceSide = field.ornamentReach * 0.75
                let graceX = x - field.side / 2 - field.ornamentReach + graceSide / 2
                let grace = shape(hand, x: graceX, y: y + height * 0.36, side: graceSide)
                context.fill(grace, with: .color(tint(hand)))
            }
        }
    }

    private func drawHit(_ judgment: Judgment, strike: SongPerformance.Strike, in context: GraphicsContext, field: Field) {
        let age = max(0, elapsed - strike.time)
        let progress = min(1, age / SongPerformance.Strike.lifetime)
        guard progress < 1 else { return }
        let hand = judgment.note.hand
        let x = field.column(hand)
        let y = field.impactY(strike.secondsToNote)
        var ink = context
        ink.opacity = min(1, (1 - progress) * 1.8)
        if !judgment.grade.keepsCombo {
            var cross = Path()
            let arm = field.side * 0.38
            cross.move(to: CGPoint(x: x - arm, y: y - arm))
            cross.addLine(to: CGPoint(x: x + arm, y: y + arm))
            cross.move(to: CGPoint(x: x + arm, y: y - arm))
            cross.addLine(to: CGPoint(x: x - arm, y: y + arm))
            ink.stroke(cross, with: .color(.white), lineWidth: 3)
            return
        }

        let travel = reduceMotion ? 0 : progress
        let side = field.side * (1 + 0.48 * travel)
        let outline = shape(hand, x: x, y: y, side: side)
        ink.fill(outline, with: .color(tint(hand).opacity(0.55)))
        ink.stroke(outline, with: .color(.white), lineWidth: 2)
        ink.fill(shape(hand, x: x, y: y, side: field.side * 0.46), with: .color(.white))
        guard !reduceMotion, judgment.grade == .perfect || judgment.grade == .good else { return }
        let reach = side / 2 + 3 + 7 * travel
        let dot = max(4, field.side * 0.13)
        for dx: CGFloat in [-1, 1] {
            for dy: CGFloat in [-1, 1] {
                let spark = CGRect(x: (x + dx * reach - dot / 2).rounded(), y: (y + dy * reach * 0.72 - dot / 2).rounded(),
                                   width: dot, height: dot)
                ink.fill(Path(spark), with: .color(judgment.grade == .perfect ? .white : tint(hand)))
            }
        }
    }

    private func tint(_ hand: Hand) -> Color { hand == .left ? SongPlayfield.mint : SongPlayfield.apricot }

    private func shape(_ hand: Hand, x: CGFloat, y: CGFloat, side: CGFloat, height: CGFloat? = nil) -> Path {
        let height = height ?? side
        let rect = CGRect(x: x - side / 2, y: y - height / 2, width: side, height: height)
        return hand == .left ? Path(rect) : Path(ellipseIn: rect)
    }
}

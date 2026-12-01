import SwiftUI
import RudimoAudio

/// The ruler, notes and strikes share the backing track's clock and horizontal scale.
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
        // Avoid rounding down at an exact integer beat after converting an authored millisecond to seconds.
        let beatIndex = Int(floor(beat + 1e-9))
        let current = chart.beatMark(beatIndex)
        Canvas { context, size in
            let field = Field(size: size, lookahead: chart.initialBeatDuration * (size.width < 500 ? 3 : 4))
            drawBeats(in: context, field: field, index: beatIndex, current: current)
            var lanes = context
            lanes.clip(to: Path(CGRect(x: 0, y: field.ruler, width: size.width, height: size.height - field.ruler)))
            drawLanes(in: lanes, field: field)
            drawNotes(in: lanes, field: field)
            for strike in strikes {
                if let judgment = strike.judgment {
                    drawHit(judgment, strike: strike, in: lanes, field: field)
                }
            }
        }
        .background(panel)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(beatIndex < 0 ? String(localized: "카운트인") : String(localized: "현재 박"))
        .accessibilityValue(Text(verbatim: current.map { String($0.number) } ?? ""))
        .accessibilityHidden(current == nil)
    }

    private struct Field {
        let size: CGSize
        let lookahead: TimeInterval
        let target: CGFloat = 40
        var ruler: CGFloat { min(19, size.height * 0.25) }
        var laneHeight: CGFloat { (size.height - ruler) / 2 }
        var speed: CGFloat { max(1, size.width - target - 12) / lookahead }
        var side: CGFloat { min(21, max(6, laneHeight * 0.58), max(12, speed * 0.09)) }

        func x(_ secondsFromNow: TimeInterval) -> CGFloat { target + secondsFromNow * speed }

        func row(_ hand: Hand) -> CGFloat { ruler + laneHeight * (hand == .left ? 0.5 : 1.5) }
    }

    private func drawBeats(in context: GraphicsContext, field: Field, index: Int, current: SongChart.BeatMark?) {
        let height = field.ruler
        let baseline = height - 1
        context.fill(Path(CGRect(x: 0, y: 0, width: field.size.width, height: height)), with: .color(.black.opacity(0.22)))
        context.fill(Path(CGRect(x: field.target, y: baseline, width: field.size.width - field.target, height: 1)),
                     with: .color(.white.opacity(0.20)))
        let font = Font.system(size: min(12, height * 0.72), weight: .bold, design: .monospaced)
        context.draw(Text(verbatim: "♩").font(font).foregroundStyle(.white.opacity(0.75)),
                     at: CGPoint(x: 14, y: height / 2))

        var next = max(-4, index + 1)
        while let mark = chart.beatMark(next) {
            let x = field.x(mark.time - elapsed)
            if x > field.size.width { break }
            let tint: Color = mark.isDownbeat ? SongPlayfield.mint : .white
            let width: CGFloat = mark.isDownbeat ? 2 : 1
            context.fill(Path(CGRect(x: x.rounded(), y: baseline, width: width, height: field.size.height - baseline)),
                         with: .color(tint.opacity(mark.isDownbeat ? 0.34 : 0.16)))
            if x > field.target + 16 {
                context.draw(Text(verbatim: String(mark.number)).font(font).foregroundStyle(tint.opacity(0.78)),
                             at: CGPoint(x: x, y: height / 2))
            }
            next += 1
        }
        if let current {
            let chip = CGRect(x: field.target - 10, y: 1, width: 21, height: max(1, height - 2))
            context.fill(Path(chip), with: .color(current.isDownbeat ? SongPlayfield.mint : .white.opacity(0.90)))
            context.draw(Text(verbatim: String(current.number)).font(font).foregroundStyle(.black),
                         at: CGPoint(x: chip.midX, y: chip.midY))
        }
    }

    private func drawLanes(in context: GraphicsContext, field: Field) {
        context.fill(Path(CGRect(x: field.target - 1, y: field.ruler, width: 3, height: field.size.height)),
                     with: .color(.white.opacity(0.78)))
        for hand in [Hand.left, .right] {
            let y = field.row(hand)
            let color = tint(hand)
            let pressed = strikes.contains { $0.hand == hand && elapsed - $0.time < 0.12 }
            context.fill(Path(CGRect(x: field.target, y: y - 1, width: field.size.width - field.target, height: 2)),
                         with: .color(.white.opacity(0.16)))
            let label = Text(verbatim: hand.rawValue).font(.system(size: min(15, field.laneHeight), weight: .black, design: .monospaced))
            context.draw(label.foregroundStyle(color), at: CGPoint(x: 14, y: y))
            let receiver = shape(hand, x: field.target, y: y, side: field.side + 4)
            context.fill(receiver, with: .color(panel))
            if pressed { context.fill(receiver, with: .color(color.opacity(0.5))) }
            context.stroke(receiver, with: .color(pressed ? .white : color.opacity(0.74)), lineWidth: pressed ? 3 : 2)
        }
    }

    private func drawNotes(in context: GraphicsContext, field: Field) {
        for index in firstVisible..<chart.notes.count {
            let note = chart.notes[index]
            let x = field.x(Double(note.millisecond) / 1000 - elapsed)
            if x > field.size.width + field.side { break }
            if x < field.target - 18 || playedNotes.contains(index) { continue }
            let hand = note.stroke.hand
            let y = field.row(hand)
            context.fill(shape(hand, x: x, y: y, side: field.side), with: .color(tint(hand)))
            if note.stroke.accent {
                context.fill(Path(CGRect(x: x - 4, y: y - field.side / 2 - 5, width: 8, height: 3)), with: .color(.white))
            }
            if note.stroke.ornament == .flam {
                context.fill(Path(CGRect(x: x - field.side / 2 - 5, y: y - 3, width: 3, height: 6)), with: .color(tint(hand)))
            }
        }
    }

    private func drawHit(_ judgment: Judgment, strike: SongPerformance.Strike, in context: GraphicsContext, field: Field) {
        let age = max(0, elapsed - strike.time)
        let progress = min(1, age / SongPerformance.Strike.lifetime)
        guard progress < 1 else { return }
        let hand = judgment.note.hand
        // Use the same calibrated offset as the grade. Late hits stay beside the receiver.
        let x = max(field.target - field.side / 2, min(field.size.width - field.side / 2,
                    field.x(strike.secondsToNote)))
        let y = field.row(hand)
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
        for dx: CGFloat in [-1, 1] {
            for dy: CGFloat in [-1, 1] {
                let spark = CGRect(x: (x + dx * reach - 2).rounded(), y: (y + dy * reach * 0.72 - 2).rounded(),
                                   width: 4, height: 4)
                ink.fill(Path(spark), with: .color(judgment.grade == .perfect ? .white : tint(hand)))
            }
        }
    }

    private func tint(_ hand: Hand) -> Color { hand == .left ? SongPlayfield.mint : SongPlayfield.apricot }

    private func shape(_ hand: Hand, x: CGFloat, y: CGFloat, side: CGFloat) -> Path {
        let rect = CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side)
        return hand == .left ? Path(rect) : Path(ellipseIn: rect)
    }
}

import SwiftUI
import RudimoAudio

/// Where things sit on a note highway. The song stage and the rudiment highway (practice and challenge)
/// share it, so heads, lanes and receivers have the same proportions on every screen.
struct HighwayField {
    let size: CGSize
    let beatDuration: TimeInterval
    /// Beats shown above the judgment line.
    let visibleBeats: CGFloat

    /// The song stage leaves `visibleBeats` out: one to two beats, aiming for 290 points between beats on
    /// a portrait phone. The rudiment highway passes the beats its scroll-speed setting shows; with a
    /// `beatDuration` of 1 it then counts in beats instead of seconds.
    init(size: CGSize, beatDuration: TimeInterval, visibleBeats: CGFloat? = nil) {
        self.size = size
        self.beatDuration = beatDuration
        let targetY = size.height - min(62, size.height * 0.12)
        self.visibleBeats = visibleBeats ?? min(2, max(1, targetY / 290))
    }

    var targetY: CGFloat { size.height - min(62, size.height * 0.12) }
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

    /// Where a head `height` tall is drawn `secondsToNote` before its time; that is negative once the
    /// note has passed the line, and the head is below it. `lateWindow` is how long after its time a
    /// hit still counts for the note, in the same unit. A note that can still be hit must not have
    /// left the field: the room under the line is small, and fast notes on a tall highway cross it in
    /// less time than that. Such a note falls below the line only as fast as takes it out of view
    /// just as its window closes.
    func noteY(_ secondsToNote: TimeInterval, height: CGFloat, lateWindow: TimeInterval) -> CGFloat {
        guard secondsToNote < 0, lateWindow > 0 else { return y(secondsToNote) }
        let wayOut = size.height - targetY + height / 2
        return targetY - secondsToNote * min(speed, wayOut / lateWindow)
    }

    /// Where a hit `secondsToNote` early (negative: late) leaves its mark: where a full head was then,
    /// kept inside the field above and by the receiver below.
    func impactY(_ secondsToNote: TimeInterval, lateWindow: TimeInterval = 0) -> CGFloat {
        max(side / 2, min(targetY + side / 3, noteY(secondsToNote, height: side, lateWindow: lateWindow)))
    }

    /// Height of a head whose nearest stroke of the same hand is `gap` points away: repeated strokes
    /// stay distinct along the time axis while keeping their full width.
    func noteHeight(sameHandGap gap: CGFloat) -> CGFloat { min(side, max(5, gap * 0.60)) }
}

/// The look of a note highway: one set of drawing routines for every screen that has one.
enum HighwayPaint {
    static let panel = Color(red: 0.08, green: 0.11, blue: 0.17)
    /// Behind the panel: the stage's background, and the base of the pads.
    static let backdrop = Color(red: 0.045, green: 0.055, blue: 0.10)

    static func tint(_ hand: Hand) -> Color { hand == .left ? HandPalette.mint : HandPalette.apricot }

    /// A square for the left hand and a circle for the right, so the hands differ by more than color.
    static func shape(_ hand: Hand, x: CGFloat, y: CGFloat, side: CGFloat, height: CGFloat? = nil) -> Path {
        let height = height ?? side
        let rect = CGRect(x: x - side / 2, y: y - height / 2, width: side, height: height)
        return hand == .left ? Path(rect) : Path(ellipseIn: rect)
    }

    static func lanes(in context: GraphicsContext, field: HighwayField) {
        let mid = field.size.width / 2
        for hand in [Hand.left, .right] {
            let start = hand == .left ? 0 : mid + field.gutter / 2
            let lane = CGRect(x: start, y: 0, width: mid - field.gutter / 2, height: field.size.height)
            context.fill(Path(lane), with: .color(tint(hand).opacity(0.055)))
            let guide = CGRect(x: field.column(hand).rounded(), y: 0, width: 1, height: field.targetY)
            context.fill(Path(guide), with: .color(tint(hand).opacity(0.27)))
        }
    }

    static func beatFontSize(_ field: HighwayField) -> CGFloat { min(20, max(13, field.side * 0.46)) }

    private static func beatFont(_ field: HighwayField) -> Font {
        .system(size: beatFontSize(field), weight: .bold, design: .monospaced)
    }

    /// A line across both lanes at `y` with the beat's number in the gutter; downbeats are mint.
    static func beatLine(in context: GraphicsContext, field: HighwayField, y: CGFloat, number: Int, isDownbeat: Bool) {
        let mid = field.size.width / 2
        let fontSize = beatFontSize(field)
        let tint: Color = isDownbeat ? HandPalette.mint : .white
        let line = CGRect(x: 0, y: y.rounded(), width: field.size.width, height: isDownbeat ? 2 : 1)
        context.fill(Path(line), with: .color(tint.opacity(isDownbeat ? 0.40 : 0.22)))
        // Close to the judgment line the number would sit under the chip of the beat being played.
        if field.targetY - y > fontSize + 8 {
            let label = CGRect(x: mid - field.gutter / 2, y: y - fontSize / 2, width: field.gutter, height: fontSize)
            context.fill(Path(label), with: .color(panel))
            context.draw(Text(verbatim: String(number)).font(beatFont(field)).foregroundStyle(tint.opacity(0.88)),
                         at: CGPoint(x: mid, y: y))
        }
    }

    /// The judgment line and, on it, the beat being played.
    static func judgmentLine(in context: GraphicsContext, field: HighwayField,
                             current: (number: Int, isDownbeat: Bool)?) {
        let mid = field.size.width / 2
        let line = CGRect(x: 0, y: field.targetY.rounded() - 1, width: field.size.width, height: 3)
        context.fill(Path(line), with: .color(.white.opacity(0.82)))
        if let current {
            let chipHeight = beatFontSize(field) + 8
            let chip = CGRect(x: mid - field.gutter / 2, y: field.targetY - chipHeight / 2,
                              width: field.gutter, height: chipHeight)
            context.fill(Path(chip), with: .color(current.isDownbeat ? HandPalette.mint : .white.opacity(0.94)))
            context.draw(Text(verbatim: String(current.number)).font(beatFont(field)).foregroundStyle(.black),
                         at: CGPoint(x: mid, y: field.targetY))
        }
    }

    /// The outlined L and R shapes on the judgment line, lit while `pressed`.
    static func receivers(in context: GraphicsContext, field: HighwayField, pressed: (Hand) -> Bool) {
        for hand in [Hand.left, .right] {
            let x = field.column(hand)
            let y = field.targetY
            let isPressed = pressed(hand)
            let receiver = shape(hand, x: x, y: y, side: field.receiverSide)
            context.fill(receiver, with: .color(panel))
            if isPressed { context.fill(receiver, with: .color(tint(hand).opacity(0.5))) }
            context.stroke(receiver, with: .color(isPressed ? .white : tint(hand)), lineWidth: isPressed ? 4 : 2)
            let font = Font.system(size: min(18, field.side * 0.53), weight: .bold, design: .monospaced)
            context.draw(Text(verbatim: hand.rawValue).font(font).foregroundStyle(tint(hand)),
                         at: CGPoint(x: x, y: y))
        }
    }

    /// One falling note with its marks. `graces` is 1 for a flam and 2 for a drag; `color` replaces the
    /// hand's tint (a missed note is grey).
    static func note(in context: GraphicsContext, field: HighwayField, hand: Hand, y: CGFloat, height: CGFloat,
                     accent: Bool, graces: Int = 0, buzz: Bool = false, color: Color? = nil) {
        let x = field.column(hand)
        let fill = color ?? tint(hand)
        context.fill(shape(hand, x: x, y: y, side: field.side, height: height), with: .color(fill))
        if accent {
            // A white rim reads at a glance; the bar beside the head keeps marking the accent when a
            // roll squeezes the head flat.
            let rim = max(2, field.side * 0.07)
            if height > rim * 3 {
                let inset = shape(hand, x: x, y: y, side: field.side - rim, height: height - rim)
                context.stroke(inset, with: .color(.white), lineWidth: rim)
            }
            let bar = CGRect(x: x + field.side / 2 + 3, y: y - 1.5, width: field.ornamentReach, height: 3)
            context.fill(Path(bar), with: .color(.white))
        }
        // Grace notes are small marks before the head, in its own color: on the pads only the main
        // stroke is played, and a mark in the other hand's color would ask for a second tap.
        let graceSide = field.ornamentReach * 0.75
        let graceX = x - field.side / 2 - field.ornamentReach + graceSide / 2
        for grace in 0..<graces {
            let graceY = y + height * 0.36 + CGFloat(grace) * graceSide * 1.3
            context.fill(shape(hand, x: graceX, y: graceY, side: graceSide), with: .color(fill))
        }
        if buzz, height >= 12 {
            let letter = Text(verbatim: "z").font(.system(size: min(height, field.side) * 0.62, weight: .black, design: .monospaced))
            context.draw(letter.foregroundStyle(panel), at: CGPoint(x: x, y: y))
        }
    }

    /// What a strike leaves where it landed: a growing outline with dot sparks for a hit, a cross for a
    /// miss or the wrong hand. `progress` runs from 0 to 1 over the effect's life.
    static func hit(in context: GraphicsContext, field: HighwayField, hand: Hand, y: CGFloat, progress: Double,
                    grade: Grade, reduceMotion: Bool) {
        guard progress < 1 else { return }
        let x = field.column(hand)
        var ink = context
        ink.opacity = min(1, (1 - progress) * 1.8)
        if !grade.keepsCombo {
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
        guard !reduceMotion, grade == .perfect || grade == .good else { return }
        let reach = side / 2 + 3 + 7 * travel
        let dot = max(4, field.side * 0.13)
        for dx: CGFloat in [-1, 1] {
            for dy: CGFloat in [-1, 1] {
                let spark = CGRect(x: (x + dx * reach - dot / 2).rounded(), y: (y + dy * reach * 0.72 - dot / 2).rounded(),
                                   width: dot, height: dot)
                ink.fill(Path(spark), with: .color(grade == .perfect ? .white : tint(hand)))
            }
        }
    }
}

extension Rudiment {
    /// A cycle played next to another one on the highway: its pattern and whether its lead is switched.
    typealias Neighbor = (rudiment: Rudiment, flipped: Bool)

    /// For each stroke, the ticks to the nearest stroke the same hand plays, in this cycle or in the
    /// ones played around it. `before` and `after` are those cycles, nil where nothing is played (the
    /// start and the end of a run). A hand that plays nowhere near counts a whole cycle. The highway
    /// flattens heads that would otherwise run into each other.
    func sameHandGaps(flipped: Bool, before: Neighbor?, after: Neighbor?) -> [Int] {
        let cycle = max(1, totalTicks)
        // Of a neighboring cycle only the stroke of each hand closest to this one matters: the last
        // one before, the first one after. By the hand that is drawn, in this cycle's ticks.
        func edge(_ neighbor: Neighbor?, offset: Int, last: Bool) -> [Hand: Int] {
            guard let neighbor else { return [:] }
            var ticks: [Hand: Int] = [:]
            for stroke in neighbor.rudiment.strokes {
                let hand = stroke.flipped(neighbor.flipped).hand
                let tick = stroke.tick + offset
                ticks[hand] = ticks[hand].map { last ? max($0, tick) : min($0, tick) } ?? tick
            }
            return ticks
        }
        let lastBefore = edge(before, offset: -max(1, before?.rudiment.totalTicks ?? 0), last: true)
        let firstAfter = edge(after, offset: cycle, last: false)
        return strokes.map { stroke in
            let hand = stroke.flipped(flipped).hand
            var nearest = cycle
            for other in strokes where other.hand == stroke.hand && other.tick != stroke.tick {
                nearest = min(nearest, abs(other.tick - stroke.tick))
            }
            if let tick = lastBefore[hand] { nearest = min(nearest, stroke.tick - tick) }
            if let tick = firstAfter[hand] { nearest = min(nearest, tick - stroke.tick) }
            return nearest
        }
    }

    /// The same for a pattern that keeps repeating as it is.
    var sameHandGaps: [Int] { sameHandGaps(flipped: false, before: (self, false), after: (self, false)) }
}

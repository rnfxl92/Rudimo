import RudimentAudio
import SwiftUI

/// Snare-drum notation on a five-line staff: noteheads in the third space, stems up, beamed per beat,
/// tuplet numbers, accents, grace notes (flam/drag), buzz slashes, rests and sticking below.
struct StaffNotationView: View {
    let rudiment: Rudiment
    var flipped = false
    var playheadTick: Double?
    var large = false

    private var currentIndex: Int? {
        guard let tick = playheadTick else { return nil }
        return rudiment.strokes.lastIndex { Double($0.tick) <= tick }
    }

    var body: some View {
        let current = currentIndex
        let notesPerBeat = max(1, (0..<rudiment.beats).map { beat in
            rudiment.strokes.filter { $0.tick / Timing.ticksPerBeat == beat }.count
        }.max() ?? 1)
        BeatGridLayout(minCellWidth: max(large ? 150 : 110, CGFloat(notesPerBeat) * (large ? 34 : 26)), spacing: 10) {
            ForEach(0..<rudiment.beats, id: \.self) { beat in
                StaffBeat(strokes: strokes(inBeat: beat), isLastBeat: beat == rudiment.beats - 1,
                          current: current, flipped: flipped, large: large)
                    .frame(height: large ? 150 : 118)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "스티킹: \(rudiment.stickingText)"))
    }

    private func strokes(inBeat beat: Int) -> [(index: Int, stroke: Stroke)] {
        rudiment.strokes.enumerated()
            .filter { $0.element.tick / Timing.ticksPerBeat == beat }
            .map { (index: $0.offset, stroke: $0.element) }
    }
}

/// Rhythmic reading of one beat: which notes are tuplets, and each note's written value.
///
/// A beat is either plain (binary), one eighth-note triplet over the whole beat, or two half-beat
/// halves that are each plain or a sixteenth-note triplet — so "three 16th-triplets + an eighth"
/// (Single Stroke Four) is written exactly like that, with the "3" only over the triplet.
struct BeatRhythm: Equatable {
    struct TupletGroup: Equatable {
        var notes: Range<Int>
        var label: String
    }

    /// Tick offset within the beat for each note.
    var offsets: [Int]
    /// Duration of each note in ticks, capped at the end of the beat.
    var durations: [Int]
    /// Written-value factor per note: 1.5 for tuplet notes (a 16th-triplet is written as a 16th).
    var scales: [Double]
    var tuplets: [TupletGroup] = []

    init(offsets: [Int]) {
        let tpb = Timing.ticksPerBeat
        let half = tpb / 2
        self.offsets = offsets
        durations = offsets.indices.map { i in (i + 1 < offsets.count ? offsets[i + 1] : tpb) - offsets[i] }
        scales = Array(repeating: 1, count: offsets.count)
        guard !offsets.isEmpty, offsets != [0] else { return }

        let points = offsets + [tpb]
        if points.allSatisfy({ $0 % 3 == 0 }) && !points.allSatisfy({ $0 % 8 == 0 }) {
            return                                                     // plain 8ths/16ths/32nds
        }
        if points.allSatisfy({ $0 % 8 == 0 }) {
            scales = Array(repeating: 1.5, count: offsets.count)       // eighth-note triplet
            tuplets = [TupletGroup(notes: offsets.indices, label: "3")]
            return
        }
        // Half-beat groups, provided no note crosses the middle of the beat.
        let crossesMiddle = offsets.indices.contains { offsets[$0] < half && offsets[$0] + durations[$0] > half }
        if !crossesMiddle {
            var groups: [TupletGroup] = []
            var scalesByHalf = scales
            var ok = true
            for h in 0..<2 {
                let indices = offsets.indices.filter { offsets[$0] / half == h }
                guard let first = indices.first, let last = indices.last else { continue }
                let rel = indices.map { offsets[$0] - h * half } + [half]
                if rel.allSatisfy({ $0 % 3 == 0 }) { continue }        // plain half
                if rel.allSatisfy({ $0 % 4 == 0 }) {                   // sixteenth-note triplet
                    for i in indices { scalesByHalf[i] = 1.5 }
                    groups.append(TupletGroup(notes: first..<(last + 1), label: "3"))
                } else {
                    ok = false
                }
            }
            if ok {
                scales = scalesByHalf
                tuplets = groups
                return
            }
        }
        // Anything else: a sextuplet over the whole beat.
        scales = Array(repeating: 1.5, count: offsets.count)
        tuplets = [TupletGroup(notes: offsets.indices, label: "6")]
    }

    /// Written value (in binary ticks) of a note.
    private func written(at i: Int) -> Double { Double(durations[i]) * scales[i] }

    private static func isDotted(_ value: Double) -> Bool {
        [36, 18, 9, 4.5].contains { abs($0 - value) < 0.01 }
    }

    /// Number of beams for a written value (0 = quarter or longer, 1 = 8th, 2 = 16th, 3 = 32nd).
    static func beams(forWritten value: Double) -> Int {
        let base = isDotted(value) ? value * 2 / 3 : value
        switch base {
        case 24...: return 0
        case 12..<24: return 1
        case 6..<12: return 2
        default: return 3
        }
    }

    func beams(at i: Int) -> Int { Self.beams(forWritten: written(at: i)) }

    func isDotted(at i: Int) -> Bool { Self.isDotted(written(at: i)) }

    /// Written value of the silence before the first note (nil if the beat starts with a note).
    var leadingRest: Double? {
        guard let first = offsets.first, first > 0 else { return nil }
        return Double(first) * (scales.first ?? 1)
    }

    var tupletLabel: String? { tuplets.first?.label }
}

private struct StaffBeat: View {
    let strokes: [(index: Int, stroke: Stroke)]
    let isLastBeat: Bool
    let current: Int?
    let flipped: Bool
    let large: Bool

    var body: some View {
        Canvas { context, size in
            draw(context, size)
        }
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let s: CGFloat = large ? 9 : 7                 // staff space
        let top = size.height * 0.30                  // first staff line
        let noteY = top + 1.5 * s                     // snare: third space from the bottom
        let stemTop = top - 2.6 * s
        let ink = Color.primary

        // Staff lines run edge to edge so neighbouring beats join up.
        for line in 0..<5 {
            let y = top + CGFloat(line) * s
            context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) },
                           with: .color(.secondary.opacity(0.55)), lineWidth: 1)
        }
        if isLastBeat {
            context.stroke(Path { $0.move(to: CGPoint(x: size.width - 1, y: top)); $0.addLine(to: CGPoint(x: size.width - 1, y: top + 4 * s)) },
                           with: .color(ink), lineWidth: 1.5)
        }

        let pad = size.width * 0.14
        let usable = size.width - 2 * pad
        func x(_ offset: Int) -> CGFloat { pad + CGFloat(offset) / CGFloat(Timing.ticksPerBeat) * usable }

        guard !strokes.isEmpty else {
            drawQuarterRest(context, center: CGPoint(x: size.width / 2, y: noteY), s: s)
            return
        }
        let offsets = strokes.map { $0.stroke.tick % Timing.ticksPerBeat }
        let rhythm = BeatRhythm(offsets: offsets)
        if let rest = rhythm.leadingRest {
            drawRest(context, center: CGPoint(x: x(0), y: noteY), s: s,
                     flags: max(1, BeatRhythm.beams(forWritten: rest)),
                     dotted: [18, 9, 4.5].contains { abs($0 - rest) < 0.01 })
        }

        let stemXs = offsets.map { x($0) + s * 0.62 }
        let beamThickness = s * 0.45
        let beamGap = s * 0.75
        let beamed = strokes.count > 1 || rhythm.beams(at: 0) > 0

        for (i, item) in strokes.enumerated() {
            let stroke = item.stroke.flipped(flipped)
            let cx = x(offsets[i])
            let isCurrent = item.index == current
            let color: Color = isCurrent ? stroke.hand.color : ink

            // Notehead.
            var head = Path(ellipseIn: CGRect(x: cx - s * 0.65, y: noteY - s * 0.47, width: s * 1.3, height: s * 0.94))
            head = head.applying(CGAffineTransform(translationX: -cx, y: -noteY).concatenating(CGAffineTransform(rotationAngle: -0.35))
                .concatenating(CGAffineTransform(translationX: cx, y: noteY)))
            if isCurrent {
                context.fill(Path(ellipseIn: CGRect(x: cx - s * 1.2, y: noteY - s * 1.2, width: s * 2.4, height: s * 2.4)),
                             with: .color(stroke.hand.color.opacity(0.18)))
            }
            context.fill(head, with: .color(color))
            if rhythm.isDotted(at: i) {
                context.fill(Path(ellipseIn: CGRect(x: cx + s, y: noteY - s * 0.55, width: s * 0.35, height: s * 0.35)), with: .color(color))
            }

            // Stem.
            if beamed || rhythm.beams(at: i) == 0 {
                context.stroke(Path { $0.move(to: CGPoint(x: stemXs[i], y: noteY - s * 0.1)); $0.addLine(to: CGPoint(x: stemXs[i], y: stemTop)) },
                               with: .color(color), lineWidth: 1.3)
            }

            // Buzz: a "z" slash across the stem.
            if stroke.ornament == .buzz {
                let midY = (noteY + stemTop) / 2
                var z = Path()
                z.move(to: CGPoint(x: stemXs[i] - s * 0.7, y: midY + s * 0.5))
                z.addLine(to: CGPoint(x: stemXs[i] + s * 0.7, y: midY - s * 0.2))
                context.stroke(z, with: .color(color), lineWidth: 2)
            }

            // Accent above the beams.
            if stroke.accent {
                let ay = stemTop - s * 1.3
                var accent = Path()
                accent.move(to: CGPoint(x: stemXs[i] - s * 0.9, y: ay - s * 0.45))
                accent.addLine(to: CGPoint(x: stemXs[i] + s * 0.3, y: ay))
                accent.addLine(to: CGPoint(x: stemXs[i] - s * 0.9, y: ay + s * 0.45))
                context.stroke(accent, with: .color(color), lineWidth: 1.6)
            }

            // Grace notes (from the other hand) just before the main note.
            let graces = stroke.ornament == .flam ? 1 : stroke.ornament == .drag ? 2 : 0
            if graces > 0 {
                drawGraces(context, count: graces, mainX: cx, noteY: noteY, s: s, color: color)
            }

            // Sticking below the staff.
            let label = (stroke.ornament == .flam ? stroke.hand.flipped.rawValue.lowercased()
                         : stroke.ornament == .drag ? String(repeating: stroke.hand.flipped.rawValue.lowercased(), count: 2) : "")
                + stroke.hand.rawValue
            context.draw(Text(label).font(.system(size: s * 1.5, weight: stroke.accent ? .heavy : .semibold, design: .rounded))
                            .foregroundStyle(stroke.hand.color),
                         at: CGPoint(x: cx, y: top + 4 * s + s * 2))
        }

        // Beams: the primary beam joins every beamed note; deeper levels join neighbours that share them.
        let levels = strokes.indices.map { rhythm.beams(at: $0) }
        if strokes.count > 1 {
            for level in 1...max(1, levels.max() ?? 1) {
                let y = stemTop + CGFloat(level - 1) * beamGap
                var i = 0
                while i < strokes.count {
                    guard levels[i] >= level else { i += 1; continue }
                    var j = i
                    while j + 1 < strokes.count && levels[j + 1] >= level { j += 1 }
                    if j > i {
                        context.fill(Path(CGRect(x: stemXs[i], y: y, width: stemXs[j] - stemXs[i] + 1.3, height: beamThickness)),
                                     with: .color(ink))
                    } else if level > 1 {
                        // Partial beam pointing at the neighbour.
                        let towardLeft = i == strokes.count - 1
                        let length = s * 1.1
                        let startX = towardLeft ? stemXs[i] - length : stemXs[i]
                        context.fill(Path(CGRect(x: startX, y: y, width: length + 1.3, height: beamThickness)), with: .color(ink))
                    } else {
                        context.fill(Path(CGRect(x: stemXs[i], y: y, width: 1.3, height: beamThickness)), with: .color(ink))
                    }
                    i = j + 1
                }
            }
        } else if levels[0] > 0 {
            // Single note shorter than a beat: flags.
            for level in 0..<levels[0] {
                var flag = Path()
                let y = stemTop + CGFloat(level) * beamGap
                flag.move(to: CGPoint(x: stemXs[0], y: y))
                flag.addQuadCurve(to: CGPoint(x: stemXs[0] + s * 1.0, y: y + s * 1.6),
                                  control: CGPoint(x: stemXs[0] + s * 1.2, y: y + s * 0.4))
                context.stroke(flag, with: .color(ink), lineWidth: 1.6)
            }
        }

        for group in rhythm.tuplets {
            let midX = (stemXs[group.notes.lowerBound] + stemXs[group.notes.upperBound - 1]) / 2
            let accented = group.notes.contains { strokes[$0].stroke.accent }
            context.draw(Text(group.label).font(.system(size: s * 1.3, weight: .semibold).italic()).foregroundStyle(.secondary),
                         at: CGPoint(x: midX, y: stemTop - s * (accented ? 2.6 : 1.1)))
        }
    }

    private func drawGraces(_ context: GraphicsContext, count: Int, mainX: CGFloat, noteY: CGFloat, s: CGFloat, color: Color) {
        let small = s * 0.62
        let xs = (0..<count).map { mainX - s * 1.5 - CGFloat(count - 1 - $0) * s * 0.95 }
        for gx in xs {
            context.fill(Path(ellipseIn: CGRect(x: gx - small * 0.6, y: noteY - small * 0.45, width: small * 1.2, height: small * 0.9)),
                         with: .color(color.opacity(0.85)))
            context.stroke(Path { $0.move(to: CGPoint(x: gx + small * 0.55, y: noteY)); $0.addLine(to: CGPoint(x: gx + small * 0.55, y: noteY - s * 2.2)) },
                           with: .color(color.opacity(0.85)), lineWidth: 1)
        }
        let topY = noteY - s * 2.2
        if count == 1 {
            // Flam: flag with a slash.
            var slash = Path()
            slash.move(to: CGPoint(x: xs[0] - small * 0.3, y: topY + s * 1.3))
            slash.addLine(to: CGPoint(x: xs[0] + small * 1.4, y: topY + s * 0.3))
            context.stroke(slash, with: .color(color.opacity(0.85)), lineWidth: 1)
        } else {
            // Drag: two grace notes beamed twice.
            for k in 0..<2 {
                context.fill(Path(CGRect(x: xs[0] + small * 0.55, y: topY + CGFloat(k) * s * 0.45,
                                         width: xs[1] - xs[0], height: s * 0.25)), with: .color(color.opacity(0.85)))
            }
        }
    }

    /// Eighth (1 flag), sixteenth (2) or thirty-second (3) rest, optionally dotted.
    private func drawRest(_ context: GraphicsContext, center: CGPoint, s: CGFloat, flags: Int, dotted: Bool) {
        let stemTop = CGPoint(x: center.x + s * 0.45, y: center.y - s * 0.75)
        let stemBottom = CGPoint(x: center.x - s * 0.25 - CGFloat(flags - 1) * s * 0.2, y: center.y + s * 1.3 + CGFloat(flags - 1) * s * 0.5)
        var stem = Path()
        stem.move(to: stemTop)
        stem.addLine(to: stemBottom)
        context.stroke(stem, with: .color(.primary), lineWidth: 1.4)
        for k in 0..<flags {
            // Each flag sits a little further down the stem.
            let t = CGFloat(k) * 0.32
            let attach = CGPoint(x: stemTop.x + (stemBottom.x - stemTop.x) * t, y: stemTop.y + (stemBottom.y - stemTop.y) * t)
            context.fill(Path(ellipseIn: CGRect(x: attach.x - s * 0.95, y: attach.y - s * 0.2, width: s * 0.55, height: s * 0.55)),
                         with: .color(.primary))
            var flag = Path()
            flag.move(to: CGPoint(x: attach.x - s * 0.7, y: attach.y + s * 0.15))
            flag.addQuadCurve(to: attach, control: CGPoint(x: attach.x - s * 0.2, y: attach.y + s * 0.35))
            context.stroke(flag, with: .color(.primary), lineWidth: 1.4)
        }
        if dotted {
            context.fill(Path(ellipseIn: CGRect(x: stemTop.x + s * 0.4, y: center.y - s * 0.45, width: s * 0.35, height: s * 0.35)),
                         with: .color(.primary))
        }
    }

    private func drawQuarterRest(_ context: GraphicsContext, center: CGPoint, s: CGFloat) {
        var rest = Path()
        rest.move(to: CGPoint(x: center.x - s * 0.2, y: center.y - s * 1.5))
        rest.addLine(to: CGPoint(x: center.x + s * 0.4, y: center.y - s * 0.6))
        rest.addLine(to: CGPoint(x: center.x - s * 0.3, y: center.y + s * 0.1))
        rest.addLine(to: CGPoint(x: center.x + s * 0.3, y: center.y + s * 0.8))
        rest.addQuadCurve(to: CGPoint(x: center.x - s * 0.1, y: center.y + s * 1.5), control: CGPoint(x: center.x - s * 0.6, y: center.y + s * 0.9))
        context.stroke(rest, with: .color(.primary), lineWidth: 1.8)
    }
}

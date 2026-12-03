import SwiftUI
import RudimoAudio

/// Shows a rudiment in the notation style chosen in settings.
struct RudimentNotation: View {
    @Environment(PracticeController.self) private var controller
    let rudiment: Rudiment
    var playheadTick: Double?
    var large = false
    /// The highway takes all the height it is offered (the practice screen sizes its card to the
    /// screen); otherwise it has a fixed height.
    var highwayFills = false
    /// With `highwayFills`, a height the screen gives the highway itself instead of its card.
    var highwayHeight: CGFloat?

    var body: some View {
        switch controller.settings.notationStyle {
        case .highway:
            let takesOffer = highwayFills && highwayHeight == nil
            RudimentHighway(rudiment: rudiment, playheadTick: playheadTick, large: large)
                .frame(height: highwayFills ? highwayHeight : (large ? 440 : 340))
                .frame(minHeight: takesOffer ? 160 : nil, maxHeight: takesOffer ? .infinity : nil)
        case .staff:
            StaffNotationView(rudiment: rudiment, flipped: controller.flipped, playheadTick: playheadTick, large: large)
                // The screenshot script takes the staff by this, and nothing else by mistake.
                .accessibilityIdentifier("notation-staff")
        case .sticking:
            NotationView(rudiment: rudiment, flipped: controller.flipped, playheadTick: playheadTick,
                         blinkBeats: controller.settings.visualBlink, large: large)
        }
    }
}

struct NotationStylePicker: View {
    @Environment(PracticeController.self) private var controller

    var body: some View {
        VStack(spacing: 8) {
            Picker(String(localized: "표기"), selection: Binding(get: { controller.settings.notationStyle },
                                                            set: { controller.settings.notationStyle = $0 })) {
                ForEach(NotationStyle.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            if controller.settings.notationStyle == .highway {
                HStack {
                    Label(String(localized: "노트 속도"), systemImage: "gauge.with.dots.needle.50percent")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker(String(localized: "노트 속도"), selection: Binding(get: { controller.settings.highwaySpeed },
                                                                      set: { controller.settings.highwaySpeed = $0 })) {
                        ForEach(HighwaySpeed.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
            }
        }
    }
}

/// How one beat of sticking is counted: the beat split into the fewest equal slots that put every
/// stroke on a slot, the counting syllable of each slot, and the tuplets to bracket.
struct BeatSlots: Equatable {
    struct Tuplet: Equatable {
        var slots: ClosedRange<Int>
        var label: String
    }

    /// Number of slots: 1, 2, 3, 4, 6, 8, 12 or 24.
    let count: Int
    /// Index (into the rudiment's strokes) of the stroke on each slot; nil where nothing is played.
    let strokes: [Int?]
    let counts: [String]
    let tuplets: [Tuplet]

    /// `strokes` are the beat's strokes as (index in the rudiment, tick offset within the beat).
    init(beat: Int, strokes beatStrokes: [(index: Int, offset: Int)]) {
        let tpb = Timing.ticksPerBeat
        let offsets = beatStrokes.map(\.offset)
        let count = [1, 2, 3, 4, 6, 8, 12, 24].first { n in offsets.allSatisfy { $0 % (tpb / n) == 0 } } ?? tpb
        self.count = count
        var slots = [Int?](repeating: nil, count: count)
        for stroke in beatStrokes {
            slots[stroke.offset / (tpb / count)] = stroke.index
        }
        strokes = slots
        counts = Self.counts(slots: count, beat: beat)
        // Brackets follow the staff notation's reading of the beat. A triplet over a 3-slot beat is an
        // eighth-note triplet over the whole beat; otherwise a "3" is a sixteenth-note triplet over
        // half of it. A "6" always spans the beat.
        tuplets = BeatRhythm(offsets: offsets).tuplets.map { group in
            guard group.label == "3", count != 3 else { return Tuplet(slots: 0...(count - 1), label: group.label) }
            let half = count / 2
            let start = offsets[group.notes.lowerBound] < tpb / 2 ? 0 : half
            return Tuplet(slots: start...(start + half - 1), label: group.label)
        }
    }

    /// "1 e & a" for sixteenths, "1 & a" for triplets, "1 &" for eighths; finer grids name only
    /// the beat, its quarters and its half, so the count stays readable.
    static func counts(slots n: Int, beat: Int) -> [String] {
        (0..<n).map { k in
            if k == 0 { return "\(beat + 1)" }
            if n == 3 { return ["&", "a"][k - 1] }
            if n.isMultiple(of: 4), k.isMultiple(of: n / 4) { return ["e", "&", "a"][k / (n / 4) - 1] }
            if n.isMultiple(of: 2), k == n / 2 { return "&" }
            return ""
        }
    }
}

/// Sticking notation for one cycle, laid out beat by beat and wrapped to the available width. Each beat
/// is counted out ("1 e & a"), with a box per slot that fills where a stroke is played, so the rhythm
/// reads without staff notation.
struct NotationView: View {
    let rudiment: Rudiment
    var flipped = false
    /// Playhead position in ticks, or nil when this rudiment is not playing.
    var playheadTick: Double?
    var blinkBeats = true
    var large = false
    @State private var width: CGFloat = 0

    private var beats: [BeatSlots] {
        (0..<max(1, rudiment.beats)).map { beat in
            let start = beat * Timing.ticksPerBeat
            let strokes = rudiment.strokes.enumerated()
                .filter { $0.element.tick >= start && $0.element.tick < start + Timing.ticksPerBeat }
                .map { (index: $0.offset, offset: $0.element.tick - start) }
            return BeatSlots(beat: beat, strokes: strokes)
        }
    }

    private func minCellWidth(slots: Int) -> CGFloat {
        let base: CGFloat = large ? 170 : 120
        let perSlot: CGFloat = large ? 40 : 30
        return max(base, CGFloat(slots) * perSlot)
    }

    /// Letter size for the densest beat: sized for its minimum cell, and smaller when the width actually
    /// available (one beat per row on a narrow screen) leaves its slots narrower than that.
    private func glyphSize(slots: Int, beats: Int) -> CGFloat {
        let maxSize: CGFloat = large ? 44 : 30
        let minCell = minCellWidth(slots: slots)
        var slotWidth = minCell / CGFloat(slots)
        if width > 0 {
            // The same column count BeatGridLayout picks; 8 pt is the cell's horizontal padding.
            let columns = BeatGridLayout.columns(fitting: Int(width / minCell), count: beats)
            slotWidth = min(slotWidth, (width / CGFloat(columns) - 8) / CGFloat(slots))
        }
        return min(maxSize, max(10, slotWidth * 0.62))
    }

    /// What VoiceOver reads for a beat: its strokes in order and its tuplets. Like the staff notation, only
    /// empty slots before the beat's first stroke are a rest; later ones are the previous note ringing on.
    private func spokenBeat(_ beat: Int, _ slots: BeatSlots) -> String {
        var words: [String] = []
        if slots.strokes.first.map({ $0 == nil }) ?? false {
            words.append(String(localized: "쉼표"))
        }
        for index in slots.strokes.compactMap({ $0 }) {
            words.append(Rudiment.stickingToken(rudiment.strokes[index].flipped(flipped)))
        }
        for tuplet in slots.tuplets {
            words.append(tuplet.label == "3" ? String(localized: "셋잇단") : String(localized: "6잇단"))
        }
        let beatSticking = words.joined(separator: " ")
        return String(localized: "\(beat + 1)박: \(beatSticking)")
    }

    private var currentIndex: Int? {
        guard let tick = playheadTick else { return nil }
        return rudiment.strokes.lastIndex { Double($0.tick) <= tick }
    }

    private var currentBeat: Int? {
        playheadTick.map { Int($0) / Timing.ticksPerBeat }
    }

    var body: some View {
        let current = currentIndex
        let beats = self.beats
        let maxSlots = beats.map(\.count).max() ?? 1
        let glyphSize = glyphSize(slots: maxSlots, beats: beats.count)
        // Every beat keeps the bracket row when any has one, so rows line up across beats.
        let hasTuplets = beats.contains { !$0.tuplets.isEmpty }
        let spokenSticking = beats.enumerated().map { spokenBeat($0.offset, $0.element) }.joined(separator: ", ")
        BeatGridLayout(minCellWidth: minCellWidth(slots: maxSlots), spacing: large ? 18 : 12) {
            ForEach(Array(beats.enumerated()), id: \.offset) { beat, slots in
                beatCell(beat, slots: slots, glyphSize: glyphSize, current: current, bracketRow: hasTuplets)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .animation(.easeOut(duration: 0.08), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "스티킹: \(spokenSticking)"))
    }

    private func beatCell(_ beat: Int, slots: BeatSlots, glyphSize: CGFloat, current: Int?, bracketRow: Bool) -> some View {
        let isCurrentBeat = blinkBeats && currentBeat == beat
        return VStack(spacing: 4) {
            SlotLayout {
                ForEach(Array(slots.counts.enumerated()), id: \.offset) { k, count in
                    // The beat number lights up while its beat plays.
                    Text(verbatim: count.isEmpty ? " " : count)
                        .font(.system(large ? .footnote : .caption2, design: .rounded, weight: k == 0 ? .heavy : .medium))
                        .foregroundStyle(k == 0 && isCurrentBeat ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                }
            }
            SlotLayout {
                ForEach(Array(slots.strokes.enumerated()), id: \.offset) { _, index in
                    if let index {
                        StrokeGlyph(stroke: rudiment.strokes[index].flipped(flipped), size: glyphSize,
                                    isCurrent: index == current)
                    } else {
                        // Nothing played here: a dot keeps the slot visible. It takes a glyph's height, so
                        // a beat without strokes lines up with its neighbours.
                        StrokeGlyph(stroke: Stroke(tick: 0, hand: .right), size: glyphSize)
                            .hidden()
                            .overlay {
                                Text(verbatim: "·")
                                    .font(.system(size: glyphSize, weight: .bold, design: .rounded))
                                    .foregroundStyle(.tertiary)
                            }
                    }
                }
            }
            SlotLayout(fills: true) {
                ForEach(Array(slots.strokes.enumerated()), id: \.offset) { _, index in
                    slotBox(index.map { rudiment.strokes[$0].flipped(flipped) }, isCurrent: index != nil && index == current)
                }
            }
            if bracketRow {
                TupletBrackets(tuplets: slots.tuplets, slots: slots.count)
                    .frame(height: large ? 18 : 14)
            }
        }
        .padding(.horizontal, 4)
    }

    /// Filled in the hand's color where a stroke is played (stronger for accents), empty otherwise.
    private func slotBox(_ stroke: Stroke?, isCurrent: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 3)
        return shape
            .fill(stroke.map { $0.hand.color.opacity(isCurrent ? 0.9 : ($0.accent ? 0.6 : 0.35)) } ?? .clear)
            .overlay { shape.strokeBorder(stroke?.hand.color.opacity(0.7) ?? Color.secondary.opacity(0.35), lineWidth: 1) }
            .frame(height: large ? 10 : 8)
            .padding(.horizontal, 2)
    }
}

/// "└─ 3 ─┘" under the slots a triplet or sextuplet covers.
private struct TupletBrackets: View {
    let tuplets: [BeatSlots.Tuplet]
    let slots: Int

    var body: some View {
        Canvas { context, size in
            let slot = size.width / CGFloat(max(1, slots))
            for tuplet in tuplets {
                let left = slot * CGFloat(tuplet.slots.lowerBound) + 3
                let right = slot * CGFloat(tuplet.slots.upperBound + 1) - 3
                let mid = (left + right) / 2
                let y = size.height / 2
                let label = context.resolve(Text(verbatim: tuplet.label).font(.caption2.weight(.semibold).italic())
                                                .foregroundStyle(.secondary))
                let gap = label.measure(in: size).width / 2 + 3
                var path = Path()
                path.move(to: CGPoint(x: left, y: 0))
                path.addLine(to: CGPoint(x: left, y: y))
                path.addLine(to: CGPoint(x: max(left, mid - gap), y: y))
                path.move(to: CGPoint(x: min(right, mid + gap), y: y))
                path.addLine(to: CGPoint(x: right, y: y))
                path.addLine(to: CGPoint(x: right, y: 0))
                context.stroke(path, with: .color(.secondary.opacity(0.6)), lineWidth: 1)
                context.draw(label, at: CGPoint(x: mid, y: y))
            }
        }
        .accessibilityHidden(true)
    }
}

struct StrokeGlyph: View {
    let stroke: Stroke
    let size: CGFloat
    var isCurrent = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let graceHand = stroke.hand.flipped
        VStack(spacing: 0) {
            Text(">")
                .font(.system(size: size * 0.55, weight: .black))
                .opacity(stroke.accent ? 1 : 0)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                switch stroke.ornament {
                case .flam:
                    graceText(graceHand.rawValue.lowercased(), hand: graceHand)
                case .drag:
                    graceText(String(repeating: graceHand.rawValue.lowercased(), count: 2), hand: graceHand)
                case .none, .buzz:
                    EmptyView()
                }
                Text(stroke.hand.rawValue)
                    .font(.system(size: size, weight: stroke.accent ? .heavy : .semibold, design: .rounded))
                    .foregroundStyle(stroke.hand.color)
            }
            Text("z")
                .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)
                .opacity(stroke.ornament == .buzz ? 1 : 0)
        }
        .padding(.horizontal, size * 0.12)
        .padding(.vertical, size * 0.06)
        .background {
            RoundedRectangle(cornerRadius: size * 0.25)
                .fill(isCurrent ? stroke.hand.color.opacity(0.22) : .clear)
        }
        .scaleEffect(isCurrent && !reduceMotion ? 1.15 : 1)
    }

    private func graceText(_ text: String, hand: Hand) -> some View {
        Text(text)
            .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
            .foregroundStyle(hand.color.opacity(0.8))
    }
}

// MARK: - Layouts

/// Splits the width into one equal slot per subview, so the count, sticking and box rows of a beat line
/// up. Content keeps its own size, centered in its slot; with `fills`, each subview fills its slot's width.
private struct SlotLayout: Layout {
    var fills = false

    private func size(of subview: LayoutSubview, slot: CGFloat) -> CGSize {
        fills ? subview.sizeThatFits(ProposedViewSize(width: slot, height: nil)) : subview.sizeThatFits(.unspecified)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let natural = subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width }
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? natural
        let slot = width / CGFloat(max(1, subviews.count))
        let height = subviews.map { size(of: $0, slot: slot).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let slot = bounds.width / CGFloat(max(1, subviews.count))
        for (i, subview) in subviews.enumerated() {
            let size = size(of: subview, slot: slot)
            subview.place(at: CGPoint(x: bounds.minX + slot * (CGFloat(i) + 0.5), y: bounds.midY), anchor: .center,
                          proposal: ProposedViewSize(width: fills ? slot : size.width, height: size.height))
        }
    }
}

/// Equal-width cells wrapped into as many columns as fit (at least `minCellWidth` each).
struct BeatGridLayout: Layout {
    var minCellWidth: CGFloat
    var spacing: CGFloat

    /// Columns for `count` cells when `fitting` of them fit side by side: as many as fit, then as few
    /// as keep that number of rows, so four beats where three fit wrap 2 + 2 rather than 3 + 1.
    static func columns(fitting: Int, count: Int) -> Int {
        guard count > 0 else { return 1 }
        let fit = max(1, min(count, fitting))
        let rows = (count + fit - 1) / fit
        return (count + rows - 1) / rows
    }

    private func rows(width: CGFloat, subviews: Subviews) -> (cellWidth: CGFloat, heights: [CGFloat], columns: Int) {
        let total = width.isFinite ? width : minCellWidth * CGFloat(subviews.count)
        let columns = Self.columns(fitting: Int(total / minCellWidth), count: subviews.count)
        let cellWidth = total / CGFloat(columns)
        var heights: [CGFloat] = []
        for start in stride(from: 0, to: subviews.count, by: columns) {
            let end = min(start + columns, subviews.count)
            let height = (start..<end).map {
                subviews[$0].sizeThatFits(ProposedViewSize(width: cellWidth, height: nil)).height
            }.max() ?? 0
            heights.append(height)
        }
        return (cellWidth, heights, columns)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? minCellWidth * CGFloat(subviews.count)
        let layout = rows(width: width, subviews: subviews)
        let height = layout.heights.reduce(0, +) + spacing * CGFloat(max(0, layout.heights.count - 1))
        return CGSize(width: width.isFinite ? width : layout.cellWidth * CGFloat(layout.columns), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = rows(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for (row, height) in layout.heights.enumerated() {
            for column in 0..<layout.columns {
                let index = row * layout.columns + column
                guard index < subviews.count else { break }
                subviews[index].place(
                    at: CGPoint(x: bounds.minX + CGFloat(column) * layout.cellWidth, y: y),
                    proposal: ProposedViewSize(width: layout.cellWidth, height: height))
            }
            y += height + spacing
        }
    }
}

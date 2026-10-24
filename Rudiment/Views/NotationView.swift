import SwiftUI
import RudimentAudio

/// Shows a rudiment in the notation style chosen in settings.
struct RudimentNotation: View {
    @Environment(PracticeController.self) private var controller
    let rudiment: Rudiment
    var playheadTick: Double?
    var large = false

    var body: some View {
        switch controller.settings.notationStyle {
        case .highway:
            HighwayView(rudiment: rudiment, large: large)
        case .staff:
            StaffNotationView(rudiment: rudiment, flipped: controller.flipped, playheadTick: playheadTick, large: large)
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

extension Hand {
    var color: Color { self == .right ? .blue : .orange }
}

/// Sticking notation for one cycle, laid out beat by beat and wrapped to the available width.
struct NotationView: View {
    let rudiment: Rudiment
    var flipped = false
    /// Playhead position in ticks, or nil when this rudiment is not playing.
    var playheadTick: Double?
    var blinkBeats = true
    var large = false

    private var notesPerBeat: Int {
        var counts = [Int](repeating: 0, count: max(1, rudiment.beats))
        for stroke in rudiment.strokes {
            counts[min(stroke.tick / Timing.ticksPerBeat, counts.count - 1)] += 1
        }
        return max(1, counts.max() ?? 1)
    }

    private var minCellWidth: CGFloat {
        let base: CGFloat = large ? 170 : 120
        let perNote: CGFloat = large ? 40 : 30
        return max(base, CGFloat(notesPerBeat) * perNote)
    }

    private var glyphSize: CGFloat {
        let maxSize: CGFloat = large ? 44 : 30
        return min(maxSize, max(14, minCellWidth / CGFloat(notesPerBeat) * 0.62))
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
        BeatGridLayout(minCellWidth: minCellWidth, spacing: large ? 18 : 12) {
            ForEach(0..<rudiment.beats, id: \.self) { beat in
                beatCell(beat, current: current)
            }
        }
        .animation(.easeOut(duration: 0.08), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "스티킹: \(rudiment.stickingText)"))
    }

    private func beatCell(_ beat: Int, current: Int?) -> some View {
        let start = beat * Timing.ticksPerBeat
        let isCurrentBeat = blinkBeats && currentBeat == beat
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isCurrentBeat ? Color.accentColor : Color.secondary.opacity(0.25))
                    .frame(width: 8, height: 8)
                Text("\(beat + 1)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            TickLayout(ticksPerBeat: Timing.ticksPerBeat) {
                ForEach(Array(rudiment.strokes.enumerated()), id: \.offset) { index, stroke in
                    if stroke.tick >= start && stroke.tick < start + Timing.ticksPerBeat {
                        StrokeGlyph(stroke: stroke.flipped(flipped), size: glyphSize,
                                    isCurrent: index == current)
                            .layoutValue(key: TickOffsetKey.self, value: stroke.tick - start)
                    }
                }
            }
            Rectangle()
                .fill(Color.secondary.opacity(0.3))
                .frame(height: 1)
        }
        .padding(.horizontal, 4)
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

private struct TickOffsetKey: LayoutValueKey {
    static let defaultValue = 0
}

/// Places each subview horizontally according to its tick offset within one beat.
private struct TickLayout: Layout {
    let ticksPerBeat: Int

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        let width = proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width }
        return CGSize(width: width.isFinite ? width : 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let fraction = CGFloat(subview[TickOffsetKey.self]) / CGFloat(ticksPerBeat)
            let x = bounds.minX + fraction * bounds.width
            subview.place(at: CGPoint(x: x, y: bounds.maxY - size.height),
                          proposal: ProposedViewSize(size))
        }
    }
}

/// Equal-width cells wrapped into as many columns as fit (at least `minCellWidth` each).
struct BeatGridLayout: Layout {
    var minCellWidth: CGFloat
    var spacing: CGFloat

    private func columns(width: CGFloat, count: Int) -> Int {
        guard width.isFinite else { return max(1, count) }
        return max(1, min(count, Int(width / minCellWidth)))
    }

    private func rows(width: CGFloat, subviews: Subviews) -> (cellWidth: CGFloat, heights: [CGFloat], columns: Int) {
        let total = width.isFinite ? width : minCellWidth * CGFloat(subviews.count)
        let columns = columns(width: total, count: subviews.count)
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

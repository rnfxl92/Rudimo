import SwiftUI
import RudimoAudio

/// A pattern's sticking as a row of chips above a note highway, with the stroke being played lit.
struct StickingStrip: View {
    let strokes: [Stroke]
    /// The stroke being played; its group is the one shown.
    var current = 0
    /// Whether the current stroke is lit. Off before playing starts and after the last note.
    var lit = true

    /// Long patterns are paged by sticking group so each hand and accent stays legible on a phone:
    /// the strokes of the group that holds `current`.
    nonisolated static func visibleRange(count: Int, activeIndex: Int) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let groupCount = (count + 8) / 9
        let groupSize = (count + groupCount - 1) / groupCount
        let groupStart = (min(max(activeIndex, 0), count - 1) / groupSize) * groupSize
        return groupStart..<min(groupStart + groupSize, count)
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Self.visibleRange(count: strokes.count, activeIndex: current), id: \.self) { index in
                let stroke = strokes[index]
                let color = HighwayPaint.tint(stroke.hand)
                let active = lit && index == current
                Text(verbatim: Rudiment.stickingToken(stroke))
                    .font(.system(.caption, design: .monospaced, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(active ? .black : color)
                    .frame(maxWidth: .infinity).padding(.vertical, 3)
                    .background(active ? color : color.opacity(0.12))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: strokes.map(Rudiment.stickingToken).joined(separator: " ")))
    }
}

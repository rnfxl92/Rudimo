import SwiftUI
import RudimoAudio

/// A note and its beat cross the lower judgment line at the same song time.
struct SongNoteHighway: View {
    let chart: SongChart
    /// The song position shown (see `SongPerformance.displayElapsed`).
    let elapsed: TimeInterval
    /// The song's own position, which strikes are timed by.
    let now: TimeInterval
    let beat: Double
    let firstVisible: Int
    let playedNotes: Set<Int>
    let strikes: [SongPerformance.Strike]
    /// How long after its time a note can still be hit (see `SongPerformance.lateHitSeconds`).
    var lateSeconds: TimeInterval = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The geometry is shared with the rudiment highway.
    typealias Field = HighwayField

    var body: some View {
        // Allow for the floating-point round trip from an authored millisecond to a beat index.
        let beatIndex = Int(floor(beat + 1e-9))
        let current = chart.beatMark(beatIndex)
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let field = Field(size: size, beatDuration: chart.initialBeatDuration)
            HighwayPaint.lanes(in: context, field: field)
            drawBeats(in: context, field: field, index: beatIndex)
            HighwayPaint.judgmentLine(in: context, field: field,
                                      current: current.map { (number: $0.number, isDownbeat: $0.isDownbeat) })
            HighwayPaint.receivers(in: context, field: field) { hand in
                strikes.contains { $0.hand == hand && now - $0.time < 0.12 }
            }
            drawNotes(in: context, field: field)
            for strike in strikes {
                if let judgment = strike.judgment {
                    let progress = min(1, max(0, now - strike.time) / SongPerformance.Strike.lifetime)
                    HighwayPaint.hit(in: context, field: field, hand: judgment.note.hand,
                                     y: field.impactY(strike.secondsToNote, lateWindow: lateSeconds), progress: progress,
                                     grade: judgment.grade, reduceMotion: reduceMotion)
                }
            }
        }
        .background(HighwayPaint.panel)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(beatIndex < 0 ? String(localized: "카운트인") : String(localized: "현재 박"))
        .accessibilityValue(Text(verbatim: current.map { String($0.number) } ?? ""))
        .accessibilityHidden(current == nil)
    }

    private func drawBeats(in context: GraphicsContext, field: Field, index: Int) {
        var next = max(-4, index + 1)
        while let mark = chart.beatMark(next) {
            let y = field.y(mark.time - elapsed)
            if y < -HighwayPaint.beatFontSize(field) { break }
            HighwayPaint.beatLine(in: context, field: field, y: y, number: mark.number, isDownbeat: mark.isDownbeat)
            next += 1
        }
    }

    /// The notes to draw `elapsed` seconds into the song, in drawing order: from `firstVisible` up to
    /// the top edge of the field, without the ones already played. Later notes come first, so a note
    /// closer to its time is drawn over one it overlaps (below the line, where the fall can be slowed,
    /// heads of one lane move closer together), as on the rudiment highway.
    nonisolated static func drawOrder(notes: [SongChart.Note], firstVisible: Int, elapsed: TimeInterval,
                                      field: Field, played: Set<Int>) -> [Int] {
        var indices: [Int] = []
        for index in firstVisible..<notes.count {
            if field.y(Double(notes[index].millisecond) / 1000 - elapsed) < -field.side { break }
            if !played.contains(index) { indices.append(index) }
        }
        return indices.reversed()
    }

    private func drawNotes(in context: GraphicsContext, field: Field) {
        for index in Self.drawOrder(notes: chart.notes, firstVisible: firstVisible, elapsed: elapsed, field: field,
                                    played: playedNotes) {
            let note = chart.notes[index]
            let secondsToNote = Double(note.millisecond) / 1000 - elapsed
            let height = field.noteHeight(at: index, in: chart.notes)
            let y = field.noteY(secondsToNote, height: height, lateWindow: lateSeconds)
            if y - field.side / 2 > field.size.height { continue }
            HighwayPaint.note(in: context, field: field, hand: note.stroke.hand, y: y,
                              height: height, accent: note.stroke.accent,
                              graces: note.stroke.ornament == .flam ? 1 : note.stroke.ornament == .drag ? 2 : 0,
                              buzz: note.stroke.ornament == .buzz)
        }
    }
}

extension HighwayField {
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

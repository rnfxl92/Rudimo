import Foundation
import RudimoAudio

/// Each recording supplies its own pulse anchors, rudiment phrases and freely timed ending.
struct SongChart {
    struct Note {
        let millisecond: Int
        let stroke: Stroke
        let rudiment: Rudiment
        let strokeCount: Int

        var pattern: String { rudiment.name }
    }

    private struct Arrangement: Decodable {
        struct Section: Decodable {
            let bar: Int
            let rudiment: Int
            let starts: [Double]
            let beatScale: Double?
            let strokeCount: Int?
            let rollIntoNext: Bool?
        }

        let beatMilliseconds: [Int]
        let beatsPerBar: Int?
        let sixteenthSwing: Double
        let sections: [Section]
        let codaMilliseconds: [Int]
        let codaRudiment: Int?

        var meter: Int { beatsPerBar ?? 4 }
    }

    let beatMilliseconds: [Int]
    let beatsPerBar: Int
    let notes: [Note]
    let restMilliseconds: [Range<Int>]

    var firstBeat: TimeInterval { Double(beatMilliseconds[0]) / 1000 }
    var initialBeatDuration: TimeInterval { Double(beatMilliseconds[4] - beatMilliseconds[0]) / 4000 }

    /// The selector shares one background read of the measured pulses for all recordings.
    static let averageBPMs = Task.detached(priority: .userInitiated) {
        var tempos: [SongTake: Int] = [:]
        for take in SongTake.allCases {
            guard let chart = try? loadArrangement(for: take, in: .main) else { continue }
            let beats = chart.beatMilliseconds
            tempos[take] = bpm(beats.count - 1, from: beats[0], to: beats[beats.count - 1])
        }
        return tempos
    }

    init(take: SongTake, bundle: Bundle = .main) throws {
        let chart = try Self.loadArrangement(for: take, in: bundle)
        let beats = chart.beatMilliseconds
        let meter = chart.meter
        beatMilliseconds = beats
        beatsPerBar = meter
        notes = try Self.arrange(chart, meter: meter)
        let ends = chart.sections.dropFirst().map(\.bar) + [(beats.count - 1) / meter]
        restMilliseconds = zip(chart.sections, ends).compactMap { section, end in
            guard section.starts.isEmpty else { return nil }
            return beats[section.bar * meter]..<beats[end * meter]
        }
    }

    private static func loadArrangement(for take: SongTake, in bundle: Bundle) throws -> Arrangement {
        let data = try Data(contentsOf: take.resource("json", in: bundle))
        let chart = try JSONDecoder().decode(Arrangement.self, from: data)
        let beats = chart.beatMilliseconds
        let meter = chart.meter
        guard meter > 0, beats.count >= 5, (beats.count - 1).isMultiple(of: meter),
              beats[0] >= 0, zip(beats, beats.dropFirst()).allSatisfy(<),
              Double(beats[beats.count - 1]) <= take.duration * 1000,
              (0.5...0.75).contains(chart.sixteenthSwing), chart.sections.first?.bar == 0,
              zip(chart.sections, chart.sections.dropFirst()).allSatisfy({ $0.bar < $1.bar }),
              chart.codaMilliseconds.allSatisfy({ $0 >= beats[beats.count - 1] && Double($0) < take.duration * 1000 }),
              zip(chart.codaMilliseconds, chart.codaMilliseconds.dropFirst()).allSatisfy(<) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return chart
    }

    private static func arrange(_ chart: Arrangement, meter: Int) throws -> [Note] {
        let beats = chart.beatMilliseconds
        let barCount = (beats.count - 1) / meter
        var notes: [Note] = []

        func append(_ stroke: Stroke, at beat: Double, pattern: Rudiment, count: Int) {
            let whole = Int(beat)
            let start = beats[whole]
            let span = whole + 1 < beats.count ? beats[whole + 1] - start : 0
            let time = start + Int((Double(span) * (beat - Double(whole))).rounded())
            notes.append(Note(millisecond: time, stroke: stroke, rudiment: pattern, strokeCount: count))
        }

        let library = Dictionary(uniqueKeysWithValues: RudimentLibrary.all.compactMap { rudiment in
            rudiment.number.map { ($0, rudiment) }
        })
        for (index, section) in chart.sections.enumerated() {
            let end = index + 1 < chart.sections.count ? chart.sections[index + 1].bar : barCount
            guard let pattern = library[section.rudiment], section.bar >= 0, section.bar < end, end <= barCount else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let count = section.strokeCount ?? pattern.strokes.count
            let scale = section.beatScale ?? 1
            guard (1...pattern.strokes.count).contains(count), scale.isFinite, scale > 0,
                  zip(section.starts, section.starts.dropFirst()).allSatisfy(<) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let phrase = pattern.strokes.prefix(count).map { stroke in
                var offset = Double(stroke.tick) / Double(Timing.ticksPerBeat)
                if stroke.tick % 12 == 6 { offset += (chart.sixteenthSwing - 0.5) / 2 }
                return (stroke: stroke, offset: offset * scale)
            }
            guard let last = phrase.last,
                  section.starts.allSatisfy({ $0 >= 0 && $0 + last.offset < Double(meter) }) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let rollsOut = section.rollIntoNext == true
            let followsRoll = index > 0 && chart.sections[index - 1].rollIntoNext == true
            for bar in section.bar..<end {
                for start in section.starts {
                    for entry in phrase {
                        let beat = Double(bar * meter) + start + entry.offset
                        if rollsOut && beat >= Double(end * meter) - 0.5 { continue }
                        if followsRoll && beat == Double(section.bar * meter) { continue }
                        append(entry.stroke, at: beat, pattern: pattern, count: count)
                    }
                }
            }
            // The five-stroke fill ends on the next downbeat, sharing it with the returning phrase.
            if rollsOut, let roll = library[7] {
                for stroke in roll.strokes.prefix(5) {
                    let beat = Double(end * meter) - 0.5 + Double(stroke.tick) / Double(Timing.ticksPerBeat)
                    append(stroke, at: beat, pattern: roll, count: 5)
                }
            }
        }
        guard let ending = library[chart.codaRudiment ?? 16] else { throw CocoaError(.fileReadCorruptFile) }
        for (index, time) in chart.codaMilliseconds.enumerated() {
            var stroke = ending.strokes[index % ending.strokes.count]
            if index == chart.codaMilliseconds.count - 1 { stroke.accent = true }
            notes.append(Note(millisecond: time, stroke: stroke, rudiment: ending, strokeCount: ending.strokes.count))
        }
        guard !notes.isEmpty, zip(notes, notes.dropFirst()).allSatisfy({ $0.millisecond < $1.millisecond }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return notes
    }

    /// The interval starting at a pulse, clamped to the first or last measured interval.
    private func beatInterval(at seconds: TimeInterval) -> Int {
        var lower = 0
        var upper = beatMilliseconds.count - 1
        while lower + 1 < upper {
            let middle = (lower + upper) / 2
            if Double(beatMilliseconds[middle]) / 1000 <= seconds { lower = middle } else { upper = middle }
        }
        return lower
    }

    /// Fractional beat for the drummer and lights, including the four clicks before track zero.
    func beat(at seconds: TimeInterval) -> Double {
        if seconds < firstBeat { return (seconds - firstBeat) / initialBeatDuration }
        let lower = beatInterval(at: seconds)
        let start = Double(beatMilliseconds[lower])
        return Double(lower) + (seconds * 1000 - start) / (Double(beatMilliseconds[lower + 1]) - start)
    }

    /// Follow the audible count-in, then each whole bar. The free coda keeps the last bar's tempo.
    func bpm(at seconds: TimeInterval) -> Int {
        if seconds < firstBeat {
            return Self.bpm(4, from: beatMilliseconds[0], to: beatMilliseconds[4])
        }
        let start = beatInterval(at: seconds) / beatsPerBar * beatsPerBar
        return Self.bpm(beatsPerBar, from: beatMilliseconds[start], to: beatMilliseconds[start + beatsPerBar])
    }

    private static func bpm(_ beats: Int, from start: Int, to end: Int) -> Int {
        Int((60_000 * Double(beats) / Double(end - start)).rounded())
    }

    struct BeatMark {
        let time: TimeInterval
        let number: Int
        let isDownbeat: Bool
    }

    /// Four audible count-in clicks, then the measured pulses. The free coda has no beat grid.
    func beatMark(_ index: Int) -> BeatMark? {
        if (-4..<0).contains(index) {
            return BeatMark(time: firstBeat + Double(index) * initialBeatDuration,
                            number: -index, isDownbeat: false)
        }
        guard beatMilliseconds.indices.contains(index) else { return nil }
        let number = index % beatsPerBar + 1
        return BeatMark(time: Double(beatMilliseconds[index]) / 1000, number: number, isDownbeat: number == 1)
    }

    /// A correctly played note supplies its recorded articulation. Free taps use an ordinary stroke.
    func playedStroke(for judgment: Judgment?) -> Stroke? {
        guard let judgment, judgment.grade.keepsCombo else { return nil }
        return notes[judgment.note.strokeIndex].stroke
    }

    func expectedNotes() -> [ExpectedNote] {
        notes.enumerated().map { index, note in
            ExpectedNote(time: Int64(note.millisecond), hand: note.stroke.hand, accent: note.stroke.accent,
                         strokeIndex: index, cycle: 0)
        }
    }
}

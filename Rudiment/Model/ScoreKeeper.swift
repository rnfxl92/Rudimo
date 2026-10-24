import Foundation
import RudimentAudio

enum Grade: String, CaseIterable, Sendable {
    case perfect, good, ok, wrongHand, miss

    var title: String {
        switch self {
        case .perfect: "Perfect"
        case .good: "Good"
        case .ok: "OK"
        case .wrongHand: String(localized: "손 틀림")
        case .miss: "Miss"
        }
    }

    var points: Double {
        switch self {
        case .perfect: 1
        case .good: 0.7
        case .ok: 0.4
        case .wrongHand: 0.1
        case .miss: 0
        }
    }

    var keepsCombo: Bool { self == .perfect || self == .good || self == .ok }
}

struct Judgment: Sendable, Equatable {
    var grade: Grade
    /// Positive = late, negative = early. Nil for misses.
    var offsetMs: Double?
    var note: ExpectedNote
}

/// Matches taps against expected strokes and keeps score. Pure value type; times are musical samples.
struct ScoreKeeper {
    struct Windows {
        var perfect = 0.035
        var good = 0.075
        var ok = 0.13
    }

    let sampleRate: Double
    var windows = Windows()
    /// When false, any hand may play any note (calibration, microphone input).
    var checkHands = true
    /// Count extra taps against accuracy. Off for the microphone, which also hears room noise.
    var penalizeStrays = true
    /// Treat a hit on a flam/drag grace note as hitting the stroke itself (microphone input hears both).
    var acceptsGraceHits = false
    /// Stop a note's window halfway to its neighbors. Off for latency calibration, whose wide window
    /// exists to catch a large unknown offset.
    var limitsReachToNeighbors = true

    private(set) var pending: [ExpectedNote] = []
    /// Every note added so far (judged ones too), by time. A note's neighbors bound its windows.
    private var timeline: [ExpectedNote] = []
    private(set) var counts: [Grade: Int] = [:]
    private(set) var combo = 0
    private(set) var maxCombo = 0
    private(set) var score = 0
    private(set) var judged = 0
    private(set) var points = 0.0
    private(set) var strayTaps = 0
    /// Stray taps made after the run began; they count against accuracy so mashing can't pass.
    private(set) var penalizedStrays = 0
    private var firstNoteTime: Int64?
    private(set) var offsetsMs: [Double] = []

    /// Every judged note in order, for timing analysis.
    struct TapRecord: Equatable {
        var hand: Hand
        var strokeIndex: Int
        /// Nil for misses.
        var offsetMs: Double?
        var points: Double
    }
    private(set) var taps: [TapRecord] = []

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
    }

    var accuracy: Double {
        let attempts = judged + penalizedStrays
        return attempts > 0 ? points / Double(attempts) : 0
    }

    var stars: Int { Self.stars(for: accuracy) }

    static func stars(for accuracy: Double) -> Int {
        switch accuracy {
        case 0.95...: 3
        case 0.85...: 2
        case 0.65...: 1
        default: 0
        }
    }

    /// The combo multiplier tops out here, at a combo of 30 ("fever"). The old cap of x11 let one
    /// long combo outweigh everything else in the score.
    static let maxMultiplier = 4

    /// Bumped when scoring changes, so best scores from older rules aren't compared with new ones.
    static let scoringVersion = 2

    /// Multiplier a note earns with `combo` notes in a row (itself included): x1, +1 every 10 notes.
    static func multiplier(forCombo combo: Int) -> Int {
        min(maxMultiplier, 1 + combo / 10)
    }

    /// Accuracy needed to unlock the next step of the speed ladder.
    static let ladderPassAccuracy = 0.9

    mutating func add(_ notes: [ExpectedNote]) {
        guard !notes.isEmpty else { return }
        pending.append(contentsOf: notes)
        pending.sort { $0.time < $1.time }
        timeline.append(contentsOf: notes)
        timeline.sort { $0.time < $1.time }
        if let first = notes.map(\.time).min() {
            firstNoteTime = min(firstNoteTime ?? first, first)
        }
    }

    /// Judges a tap. Returns nil for a stray tap that is not close to any expected note.
    mutating func tap(hand: Hand?, at sample: Double) -> Judgment? {
        let window = windows.ok * sampleRate
        func distance(_ i: Int) -> Double { abs(sample - Double(pending[i].time)) }
        let candidates = pending.indices.filter { i in
            let delta = sample - Double(pending[i].time)
            guard abs(delta) <= window else { return false }
            let reach = reach(of: pending[i])
            return delta < 0 ? -delta <= reach.early : delta <= reach.late
        }
        guard !candidates.isEmpty else {
            strayTaps += 1
            // Taps during the count-in are free; extra taps once notes are due cost accuracy.
            if penalizeStrays, let first = firstNoteTime, sample >= Double(first) - window {
                penalizedStrays += 1
                combo = 0
            }
            return nil
        }
        let nearest = candidates.min { distance($0) < distance($1) }!
        var chosen = nearest
        var handMatches = true
        if checkHands, let hand {
            if let sameHand = candidates.filter({ pending[$0].hand == hand }).min(by: { distance($0) < distance($1) }) {
                chosen = sameHand
            } else {
                handMatches = false
            }
        }
        let note = pending.remove(at: chosen)
        let offset = gradedOffset(of: sample, for: note) / sampleRate
        // Precision is relative to the subdivision: halfway to the next note is never "Perfect".
        let gaps = neighborGaps(of: note, hand: nil)
        let half = (offset < 0 ? gaps.before : gaps.after) / 2 / sampleRate
        let grade: Grade
        if !handMatches {
            grade = .wrongHand
        } else if abs(offset) <= min(windows.perfect, half * 0.75) {
            grade = .perfect
        } else if abs(offset) <= min(windows.good, half * 0.9) {
            grade = .good
        } else {
            grade = .ok
        }
        offsetsMs.append(offset * 1000)
        let judgment = Judgment(grade: grade, offsetMs: offset * 1000, note: note)
        record(judgment)
        return judgment
    }

    /// Timing offset in samples used for the grade (positive = late). With `acceptsGraceHits`, a hit
    /// anywhere from the first grace note to the stroke counts as on time. Matching uses the plain
    /// distance, so a grace window never pulls a hit away from the previous note.
    private func gradedOffset(of sample: Double, for note: ExpectedNote) -> Double {
        let time = Double(note.time)
        guard acceptsGraceHits, note.graceLead > 0, sample < time else { return sample - time }
        let grace = time - Double(note.graceLead)
        return sample >= grace ? 0 : sample - grace
    }

    /// How early and how late (samples) a hit may be and still belong to `note`: halfway to the
    /// previous and to the next note (same-hand ones when hands are checked), capped by the OK window.
    /// Each side is bounded separately, so a close neighbor on one side doesn't shrink the other.
    private func reach(of note: ExpectedNote) -> (early: Double, late: Double) {
        let window = windows.ok * sampleRate
        guard limitsReachToNeighbors else { return (window, window) }
        let gaps = neighborGaps(of: note, hand: checkHands ? note.hand : nil)
        return (min(window, gaps.before / 2), min(window, gaps.after / 2))
    }

    /// Distance (samples) to the nearest earlier and later note at another time, optionally of one hand.
    private func neighborGaps(of note: ExpectedNote, hand: Hand?) -> (before: Double, after: Double) {
        // Binary search for the first note at or after `note.time`.
        var low = 0
        var high = timeline.count
        while low < high {
            let mid = (low + high) / 2
            if timeline[mid].time < note.time { low = mid + 1 } else { high = mid }
        }
        var before = Double.infinity
        var after = Double.infinity
        if let i = timeline[..<low].lastIndex(where: { hand == nil || $0.hand == hand }) {
            before = Double(note.time - timeline[i].time)
        }
        if let i = timeline[low...].firstIndex(where: { $0.time > note.time && (hand == nil || $0.hand == hand) }) {
            after = Double(timeline[i].time - note.time)
        }
        return (before, after)
    }

    /// Marks every note whose window has fully passed as missed.
    mutating func expire(before sample: Double) -> [Judgment] {
        let limit = sample - windows.ok * sampleRate
        var missed: [Judgment] = []
        while let first = pending.first, Double(first.time) < limit {
            pending.removeFirst()
            let judgment = Judgment(grade: .miss, offsetMs: nil, note: first)
            record(judgment)
            missed.append(judgment)
        }
        return missed
    }

    /// Median timing offset of all judged taps (used for latency calibration).
    var medianOffsetMs: Double? {
        guard !offsetsMs.isEmpty else { return nil }
        let sorted = offsetsMs.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }

    private mutating func record(_ judgment: Judgment) {
        taps.append(TapRecord(hand: judgment.note.hand, strokeIndex: judgment.note.strokeIndex,
                              offsetMs: judgment.offsetMs, points: judgment.grade.points))
        counts[judgment.grade, default: 0] += 1
        judged += 1
        points += judgment.grade.points
        if judgment.grade.keepsCombo {
            combo += 1
            maxCombo = max(maxCombo, combo)
            let base = judgment.grade == .perfect ? 100 : judgment.grade == .good ? 70 : 40
            score += base * Self.multiplier(forCombo: combo)
        } else {
            combo = 0
        }
    }
}

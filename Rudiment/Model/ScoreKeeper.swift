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

    private(set) var pending: [ExpectedNote] = []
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

    /// Accuracy needed to unlock the next step of the speed ladder.
    static let ladderPassAccuracy = 0.9

    mutating func add(_ notes: [ExpectedNote]) {
        pending.append(contentsOf: notes)
        pending.sort { $0.time < $1.time }
        if let first = notes.map(\.time).min() {
            firstNoteTime = min(firstNoteTime ?? first, first)
        }
    }

    /// Judges a tap. Returns nil for a stray tap that is not close to any expected note.
    mutating func tap(hand: Hand?, at sample: Double) -> Judgment? {
        let window = windows.ok * sampleRate
        let candidates = pending.indices.filter { abs(Double(pending[$0].time) - sample) <= window }
        guard !candidates.isEmpty else {
            strayTaps += 1
            // Taps during the count-in are free; extra taps once notes are due cost accuracy.
            if penalizeStrays, let first = firstNoteTime, sample >= Double(first) - window {
                penalizedStrays += 1
                combo = 0
            }
            return nil
        }
        func distance(_ i: Int) -> Double { abs(Double(pending[i].time) - sample) }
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
        let offset = (sample - Double(note.time)) / sampleRate
        let grade: Grade
        if !handMatches {
            grade = .wrongHand
        } else if abs(offset) <= windows.perfect {
            grade = .perfect
        } else if abs(offset) <= windows.good {
            grade = .good
        } else {
            grade = .ok
        }
        offsetsMs.append(offset * 1000)
        let judgment = Judgment(grade: grade, offsetMs: offset * 1000, note: note)
        record(judgment)
        return judgment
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
            // Combo multiplier: x1 at the start, +1 every 10 notes, capped at x11.
            score += base * (1 + min(combo, 100) / 10)
        } else {
            combo = 0
        }
    }
}

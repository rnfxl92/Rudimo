import Foundation
import RudimoAudio

/// Practice-time bookkeeping for one playback session. The session is split into segments, one per
/// rudiment and tempo (and per checkpoint), and each finished segment is handed back for recording.
/// The clock is injected so the accounting can be tested.
struct PracticeSegments {
    struct Finished: Equatable {
        /// nil for time that isn't practice on a rudiment (calibration clicks).
        var rudimentID: String?
        var seconds: Double
        var bpm: Int
        /// How long this tempo has been held, across checkpoints.
        var tempoHeldSeconds: Double
    }

    var now: () -> Date = Date.init
    private(set) var start: Date?
    private(set) var rudimentID: String?
    private(set) var bpm = 0
    /// When the current tempo started; checkpoints split segments but not the tempo hold.
    private var tempoSince: Date?
    /// Seconds of the segments already finished in this session.
    private var finishedSeconds = 0.0

    var isRunning: Bool { start != nil }

    /// Seconds played in this session, including the running segment.
    var sessionSeconds: Double {
        finishedSeconds + (start.map { now().timeIntervalSince($0) } ?? 0)
    }

    /// Seconds since the running segment started.
    var segmentSeconds: Double? {
        start.map { now().timeIntervalSince($0) }
    }

    mutating func beginSession() {
        start = nil
        finishedSeconds = 0
    }

    /// Starts a segment. `continuing` keeps the tempo hold of the previous segment (a checkpoint).
    mutating func begin(rudimentID: String?, bpm: Int, continuing: Bool = false) {
        let date = now()
        start = date
        if !continuing || tempoSince == nil { tempoSince = date }
        self.rudimentID = rudimentID
        self.bpm = bpm
    }

    /// Ends the running segment and returns it, or nil if none was running.
    mutating func end() -> Finished? {
        guard let start else { return nil }
        let date = now()
        let seconds = date.timeIntervalSince(start)
        finishedSeconds += seconds
        self.start = nil
        return Finished(rudimentID: rudimentID, seconds: seconds, bpm: bpm,
                        tempoHeldSeconds: date.timeIntervalSince(tempoSince ?? start))
    }

    /// Ends the running segment and starts the next one on the same rudiment and tempo, so a crash
    /// loses at most the time since the last checkpoint.
    mutating func checkpoint() -> Finished? {
        guard isRunning else { return nil }
        let id = rudimentID
        let tempo = bpm
        let finished = end()
        begin(rudimentID: id, bpm: tempo, continuing: true)
        return finished
    }
}

/// What the engine plays: the pattern pool, the pattern to start on, and the routine steps.
struct PatternPlan: Equatable {
    var pool: [Rudiment]
    var index = 0
    var routine: [RoutineStepPlan] = []

    /// The quarter-note click played during latency calibration.
    static let calibrationClick = Rudiment(id: "calibration", number: nil, name: "Calibration", category: .warmups,
                                           beats: 1, strokes: [Stroke(tick: 0, hand: .right)])

    /// - Parameters:
    ///   - currentID: rudiment random mode should keep playing (the one heard, or the selection).
    ///   - randomIndex: picks a start index in `0..<count` when random mode has no current rudiment.
    static func make(gameMode: GameMode?, routine: Routine?, random: Bool, randomPool: [Rudiment],
                     selected: Rudiment?, currentID: String?, scaledBPM: (Int) -> Int,
                     rudiment: (String) -> Rudiment?, randomIndex: (Int) -> Int) -> PatternPlan {
        if gameMode == .calibration { return PatternPlan(pool: [calibrationClick]) }
        if gameMode == .challenge { return PatternPlan(pool: selected.map { [$0] } ?? []) }
        if let routine {
            // Each distinct rudiment once in the pool; steps refer to it by index.
            var unique: [Rudiment] = []
            for step in routine.steps where !unique.contains(where: { $0.id == step.rudimentID }) {
                if let found = rudiment(step.rudimentID) { unique.append(found) }
            }
            let ids = unique.map(\.id)
            let steps = routine.steps.compactMap { step in
                ids.firstIndex(of: step.rudimentID).map {
                    RoutineStepPlan(patternIndex: $0, cycles: max(1, step.cycles), bpm: Double(scaledBPM(step.bpm)))
                }
            }
            return PatternPlan(pool: unique, routine: steps)
        }
        if random {
            let pool = randomPool.isEmpty ? (selected.map { [$0] } ?? []) : randomPool
            var index = 0
            if let currentID, let found = pool.firstIndex(where: { $0.id == currentID }) {
                index = found
            } else if !pool.isEmpty {
                index = randomIndex(pool.count)
            }
            return PatternPlan(pool: pool, index: index)
        }
        return PatternPlan(pool: selected.map { [$0] } ?? [])
    }
}

extension PlaybackSnapshot {
    /// The lead of the cycle at the judgment line: the bar being heard, or during the count-in the
    /// first cycle once it is generated (until then the lead the run started with).
    var leadAtTheLine: Bool {
        guard let bar, bar.isCountIn else { return flipped }
        return upcomingBars.first { !$0.isCountIn }?.flipped ?? flipped
    }

    /// The playhead as the screen shows it: held at the start of the current note, or of the beat
    /// during the count-in and rests. That is all the notation and the count-in read, and it changes
    /// a few times per beat instead of on every poll.
    func heldAtNote(of rudiment: Rudiment?) -> PlaybackSnapshot {
        var shown = self
        shown.upcomingBars = []
        shown.overrun = 0
        guard let bar else {
            shown.tick = 0
            return shown
        }
        var start = Double(Int(tick) / Timing.ticksPerBeat * Timing.ticksPerBeat)
        if !bar.isCountIn, let stroke = rudiment?.strokes.last(where: { Double($0.tick) <= tick }) {
            start = max(start, Double(stroke.tick))
        }
        shown.tick = start
        return shown
    }
}

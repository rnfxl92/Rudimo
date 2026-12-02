import Foundation
import RudimoAudio

/// Live numbers shown while a challenge runs.
struct GameHUD: Equatable {
    var score = 0
    var combo = 0
    var accuracy = 0.0
    var judged = 0
    var lastJudgment: Judgment?
    /// Increments with every judgment so the UI can re-trigger its flash animation.
    var judgmentSerial = 0
    var calibrationTaps = 0
    /// Input used by the running game.
    var input: ChallengeInput = .touch
    /// Increments with every hit the microphone detects.
    var micHits = 0

    /// Score multiplier the next kept-combo note earns.
    var multiplier: Int { ScoreKeeper.multiplier(forCombo: combo) }
    /// Fever: the combo reached the top multiplier.
    var isFever: Bool { multiplier >= ScoreKeeper.maxMultiplier }
}

/// Identifies a note of the run: its sequencer cycle and its stroke in the pattern.
struct NoteKey: Hashable {
    var cycle: Int
    var strokeIndex: Int

    init(cycle: Int, strokeIndex: Int) {
        self.cycle = cycle
        self.strokeIndex = strokeIndex
    }

    init(_ note: ExpectedNote) {
        self.init(cycle: note.cycle, strokeIndex: note.strokeIndex)
    }
}

/// A judged note, kept briefly so the stage can draw its effect.
struct JudgmentEvent: Equatable {
    var judgment: Judgment
    /// Host time (`CACurrentMediaTime` base) of the judgment, to animate from.
    var hostTime: Double
}

/// One challenge or latency-calibration run: scoring, the HUD numbers and the result. It knows
/// nothing about audio or views; the controller feeds it expected notes and hits in musical-sample
/// time, so the rules can be tested on their own.
struct GameSession {
    enum Result: Equatable {
        case challenge(ChallengeOutcome)
        /// Median timing offset of the taps in ms, or nil when there were too few taps.
        case calibration(Double?)
    }

    /// How long judged notes stay in `recentJudgments` for effects.
    static let effectSeconds = 0.6

    let mode: GameMode
    let input: ChallengeInput
    /// The rudiment a challenge plays (nil for calibration).
    let rudiment: Rudiment?
    let bpm: Int
    private(set) var keeper: ScoreKeeper
    private(set) var hud = GameHUD()
    /// Judgments of the last `effectSeconds`, oldest first.
    private(set) var recentJudgments: [JudgmentEvent] = []
    /// Grade of every note judged so far, so the stage can take hit notes off the highway.
    private(set) var judgedNotes: [NoteKey: Grade] = [:]

    init(mode: GameMode, input: ChallengeInput, sampleRate: Double, rudiment: Rudiment?, bpm: Int) {
        self.mode = mode
        self.input = input
        self.rudiment = rudiment
        self.bpm = bpm
        var keeper = ScoreKeeper(sampleRate: sampleRate)
        if mode == .calibration {
            keeper.checkHands = false
            keeper.windows.ok = 0.3
            keeper.limitsReachToNeighbors = false
        }
        if input == .microphone {
            // The microphone can't tell hands apart and also hears the room.
            keeper.checkHands = false
            keeper.penalizeStrays = false
            // Fast flams arrive as two hits (grace + stroke) once the cluster window gets short.
            keeper.acceptsGraceHits = true
        }
        self.keeper = keeper
        hud.input = input
    }

    /// Notes are still waiting to be hit or to expire.
    var hasPendingNotes: Bool { !keeper.pending.isEmpty }
    /// Seconds after its time until which the scorer still gives a hit to a note.
    var lateWindow: Double { keeper.windows.ok }

    mutating func add(_ notes: [ExpectedNote]) {
        keeper.add(notes)
    }

    /// Judges a hit at `sample` (musical-sample time, latency already compensated). `hand` is nil
    /// for the microphone. Returns nil for a stray hit.
    @discardableResult
    mutating func hit(hand: Hand?, atSample sample: Double, hostTime: Double) -> Judgment? {
        if input == .microphone { hud.micHits += 1 }
        let judgment = keeper.tap(hand: hand, at: sample)
        record(judgment.map { [$0] } ?? [], hostTime: hostTime)
        return judgment
    }

    /// Marks notes whose window has passed before `sample` as missed.
    mutating func expire(before sample: Double, hostTime: Double) {
        let missed = keeper.expire(before: sample)
        // Calibration only counts taps; misses there are just clicks that weren't tapped.
        guard mode == .challenge else { return }
        record(missed, hostTime: hostTime)
    }

    private mutating func record(_ judgments: [Judgment], hostTime: Double) {
        var next = hud
        next.score = keeper.score
        next.combo = keeper.combo
        next.accuracy = keeper.accuracy
        next.judged = keeper.judged
        next.calibrationTaps = keeper.offsetsMs.count
        if let last = judgments.last {
            next.lastJudgment = last
            next.judgmentSerial += 1
        }
        // Called on every poll during a challenge: only an actual change may invalidate the views.
        if next != hud { hud = next }
        recentJudgments.removeAll { hostTime - $0.hostTime > Self.effectSeconds }
        recentJudgments += judgments.map { JudgmentEvent(judgment: $0, hostTime: hostTime) }
        for judgment in judgments { judgedNotes[NoteKey(judgment.note)] = judgment.grade }
    }

    /// Ends the run: every note still pending counts as missed.
    func result(minimumCalibrationTaps: Int) -> Result {
        var keeper = keeper
        _ = keeper.expire(before: .infinity)
        switch mode {
        case .challenge:
            var outcome = ChallengeOutcome(bpm: bpm, accuracy: keeper.accuracy, stars: keeper.stars,
                                           score: keeper.score, maxCombo: keeper.maxCombo, counts: keeper.counts)
            outcome.analysis = TimingAnalysis(taps: keeper.taps, strokeCount: rudiment?.strokes.count ?? 0)
            outcome.microphone = input == .microphone
            outcome.rudimentID = rudiment?.id
            outcome.penalizedStrays = keeper.penalizedStrays
            return .challenge(outcome)
        case .calibration:
            guard keeper.offsetsMs.count >= minimumCalibrationTaps else { return .calibration(nil) }
            return .calibration(keeper.medianOffsetMs)
        }
    }
}

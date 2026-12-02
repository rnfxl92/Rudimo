import Foundation
import Observation
import QuartzCore
import UIKit
import RudimoAudio

enum GameMode: Equatable {
    /// Rhythm-game run of the selected rudiment with scoring.
    case challenge
    /// Tap along with quarter-note clicks to measure input latency.
    case calibration
}

/// Main-thread state for the practice screen. Bridges SwiftUI and the audio engine.
@MainActor
@Observable
final class PracticeController {
    let library: UserLibrary

    var settings: PracticeSettings {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            if settings.metronomeSound != oldValue.metronomeSound {
                engine?.setMetronomeSound(settings.metronomeSound)
            }
            if settings.micSensitivity != oldValue.micSensitivity {
                engine?.setMicrophoneSensitivity(settings.micSensitivity)
            }
            // A running routine keeps its pool: resending it would reset the engine's pattern index
            // mid-step. (Routine tempo can't be changed while playing.)
            let routineRunning = isPlaying && activeRoutine != nil
            if !routineRunning,
               settings.random != oldValue.random || settings.routineTempoPercent != oldValue.routineTempoPercent {
                pushPatterns()
            }
            pushSettings()
            updateIdleTimer()
            if settings.reminderEnabled != oldValue.reminderEnabled || settings.reminderHour != oldValue.reminderHour
                || settings.reminderMinute != oldValue.reminderMinute {
                PracticeReminder.reschedule(settings: settings, library: library)
            }
        }
    }

    var selectedID: String? {
        didSet {
            guard selectedID != oldValue else { return }
            // A challenge is bound to the rudiment it started with; switching cancels it.
            if gameMode == .challenge { stop() }
            if isPlaying, selectedRoutine != nil || oldValue?.hasPrefix(Routine.selectionPrefix) == true {
                // Switching into or out of a routine restarts the transport cleanly.
                stop()
            }
            if !isPlaying, let rudiment = selectedRudiment {
                bpm = library.stats(for: rudiment.id).lastBPM ?? rudiment.defaultTempo
            }
            pushPatterns()
        }
    }

    var bpm: Int = 80 {
        didSet {
            let clamped = min(Int(SequencerCore.maxBPM), max(Int(SequencerCore.minBPM), bpm))
            if clamped != bpm { bpm = clamped; return }
            guard bpm != oldValue, !applyingSnapshot, gameMode != .calibration else { return }
            engine?.setBPM(Double(bpm))
        }
    }

    var flipped = false {
        didSet {
            guard flipped != oldValue, !applyingSnapshot else { return }
            engine?.setFlipped(flipped)
        }
    }

    /// The lead of the cycle at the judgment line. A switch the player asks for (`flipped`) is only
    /// played from a later cycle on; what follows the playback, like the sticking above a highway and
    /// its spoken description, shows this one so it never disagrees with the notes.
    var soundingFlipped: Bool { (isPlaying ? soundingLead : nil) ?? flipped }
    /// `leadAtTheLine` of the newest snapshot, kept so views are redrawn only when it changes; nil
    /// until a run's first bar is heard, while the highway still previews the lead asked for.
    private var soundingLead: Bool?

    private(set) var isPlaying = false
    private(set) var playback = PlaybackSnapshot()
    private(set) var sessionSeconds: Double = 0
    private(set) var showPostureReminder = false

    // Game
    private(set) var gameMode: GameMode?
    private(set) var hud = GameHUD()
    /// Microphone input level, 0–1 (only with microphone input). Kept out of `hud` so the level
    /// meter alone redraws when it moves, not every view that shows the score.
    private(set) var micLevel: Float = 0
    /// Set when a challenge finishes; the UI presents it and clears it.
    var challengeResult: ChallengeOutcome?
    /// Set when calibration finishes: the new input offset in ms, or nil if there were too few taps.
    private(set) var calibrationResult: Double??
    private(set) var padHits: [Hand: Int] = [:]
    /// Shown to the user when the audio engine cannot start.
    var audioError: String?

    static let challengeBeats = 32
    static let calibrationClicks = 16
    /// Calibration clicks at a fixed, moderate tempo: at fast tempos the ±300 ms window would reach
    /// the neighboring click and could flip the measured offset.
    static let calibrationBPM = 90
    static let checkpointSeconds = 60.0
    static let ladderStep = 5
    static let microphoneJudgeDelay = 0.3

    /// The running challenge or calibration.
    @ObservationIgnored private var game: GameSession?
    /// Judgments of the last moment, for the stage's hit effects (read every frame, so not observed).
    var recentJudgments: [JudgmentEvent] { game?.recentJudgments ?? [] }
    /// Grades of the notes judged so far in the running challenge (read every frame, so not observed).
    var judgedNotes: [NoteKey: Grade] { game?.judgedNotes ?? [:] }
    /// How long after a note of the running game crosses the line on screen a hit still counts for
    /// it. With the pads that is the scorer's late window: the stage is shown by the clock hits are
    /// judged by (see `displayDelaySeconds`). A microphone hit is judged earlier than it is reported
    /// by its offset, which moves the window on a stage that stays with the sound. Zero outside a game.
    var lateHitSeconds: Double {
        guard let game else { return 0 }
        return game.input == .microphone ? max(0, game.lateWindow + settings.micOffsetMs / 1000) : game.lateWindow
    }
    /// Host time of the latest pad tap per hand, for the stage's lane flash.
    @ObservationIgnored private(set) var lastPadTap: [Hand: Double] = [:]
    @ObservationIgnored private var lastMicLevelUpdate: CFTimeInterval = 0
    /// Microphone configuration of the running game; nil for touch input and plain practice.
    @ObservationIgnored private var gameMicrophone: MicrophoneOptions?
    /// Identifies a game start waiting for microphone permission; cleared by `stop()`.
    @ObservationIgnored private var pendingStart: UUID?

    @ObservationIgnored private var engine: PracticeEngine?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    /// When the I/O unit was first seen not rendering during playback (render watchdog).
    @ObservationIgnored private var engineStalledSince: Date?
    @ObservationIgnored private var segments = PracticeSegments()
    /// Rudiment the engine was told to start on in random mode (the snapshot doesn't know it yet).
    @ObservationIgnored private var randomStartID: String?
    @ObservationIgnored private var lastPostureReminder: Date?
    @ObservationIgnored private var tapTimes: [Date] = []
    @ObservationIgnored private var applyingSnapshot = false
    /// Rudiment IDs of every pattern pool sent to the engine, by generation. The audio thread only
    /// reports pool indices, so snapshots are resolved against the pool they were generated from.
    @ObservationIgnored private var poolsByGeneration: [Int: [String]] = [:]
    @ObservationIgnored private var patternGeneration = 0
    @ObservationIgnored private var currentRun = 0
    @ObservationIgnored private var lastSentMix: MixSettings?
    @ObservationIgnored private var lastSentConfig: SequencerConfig?
    @ObservationIgnored private var lastSentRoutine: [RoutineStepPlan]?
    /// Pattern index sent with the newest pool (`patternGeneration`).
    @ObservationIgnored private var lastSentPatternIndex = 0

    init(library: UserLibrary) {
        self.library = library
        self.settings = PracticeSettings.load()
        #if DEBUG
        // Store screenshots: `-screenshotRudiment builtin.flamacue` opens with that rudiment selected.
        let start = UserDefaults.standard.string(forKey: "screenshotRudiment").flatMap { library.rudiment(id: $0) }
        #else
        let start: Rudiment? = nil
        #endif
        let first = start ?? RudimentLibrary.all.first
        self.selectedID = first?.id
        self.bpm = first.map { library.stats(for: $0.id).lastBPM ?? $0.defaultTempo } ?? 80
    }

    var selectedRudiment: Rudiment? {
        selectedID.flatMap { library.rudiment(id: $0) }
    }

    /// The selected routine, when the selection is a routine rather than a rudiment.
    var selectedRoutine: Routine? {
        guard let key = selectedID, key.hasPrefix(Routine.selectionPrefix) else { return nil }
        return library.routine(id: String(key.dropFirst(Routine.selectionPrefix.count)))
    }

    /// Routine being played right now (nil in normal practice and games).
    var activeRoutine: Routine? { gameMode == nil ? selectedRoutine : nil }

    /// Set when a routine finished; the UI shows it and clears it.
    var completedRoutine: Routine?

    /// The rudiment currently heard (differs from the selection in random mode).
    var activeRudiment: Rudiment? {
        if isPlaying, let id = playback.rudimentID, let rudiment = library.rudiment(id: id) {
            return rudiment
        }
        return selectedRudiment
    }

    var nextRudiment: Rudiment? {
        playback.nextRudimentID.flatMap { library.rudiment(id: $0) }
    }

    var randomPool: [Rudiment] {
        library.allRudiments.filter { settings.random.categories.contains($0.category) }
    }

    // MARK: Transport

    func togglePlay() {
        isPlaying ? stop() : play()
    }

    // MARK: Game

    /// Next speed-ladder tempo for a rudiment: one step above the best cleared BPM.
    /// Live playhead for smooth drawing (reads the engine directly instead of the 60 Hz snapshot).
    /// `tick` is relative to the start of the current cycle and negative during the count-in.
    /// One cycle as the highway should draw it.
    struct CyclePreview {
        /// The sequencer's cycle number, matching `ExpectedNote.cycle`.
        var cycle = 0
        var rudiment: Rudiment
        var flipped: Bool
        var isGap: Bool
    }

    struct LivePlayhead {
        /// Ticks since the start of `cycles[0]`; negative during the count-in.
        var tick: Double
        /// The current cycle followed by the ones scheduled after it. Ends early when the run
        /// (routine, challenge) ends. Random mode can't be predicted and repeats the current rudiment.
        var cycles: [CyclePreview]
        /// The cycle played just before `cycles[0]`, when the highway was drawing while it played.
        var passed: CycleTrail.Played?
        var isGap: Bool
        /// Tempo of the bar being heard (differs from `bpm` during ramps and right after a change).
        var bpm: Double
    }

    /// Remembers the cycle that was playing before the current one. The sequencer only looks ahead,
    /// but what a cycle leaves on the highway outlives it by a moment: the receiver its last stroke
    /// lit, and in a challenge a note that can still be hit late.
    struct CycleTrail {
        /// A cycle as it was heard: at the tempo of its bar.
        struct Played {
            var cycle: CyclePreview
            var bpm: Double

            /// How many times longer one of its ticks lasted than a tick does at `bpm`.
            func stretch(at bpm: Double) -> Double { bpm / max(self.bpm, 1) }
        }

        private var run: Int?
        private var current: Played?
        /// The cycle before the current one; nil at the start of a run and after the highway was away.
        private(set) var passed: Played?

        /// Call with the cycle now playing and its tempo each time it is worked out; nil during the
        /// count-in, when the first cycle is still a prediction.
        mutating func advance(run: Int, to cycle: CyclePreview?, bpm: Double) {
            defer {
                self.run = run
                current = cycle.map { Played(cycle: $0, bpm: bpm) }
            }
            guard let cycle, self.run == run, let last = current else {
                passed = nil
                return
            }
            // Asked again within the same cycle: what came before it hasn't changed.
            if cycle.cycle == last.cycle.cycle { return }
            // After a gap of more than one cycle nothing of the remembered one is left on screen.
            passed = cycle.cycle == last.cycle.cycle + 1 ? last : nil
        }
    }

    func livePlayhead(lookaheadCycles: Int = 4) -> LivePlayhead? {
        guard isPlaying, let engine else { return nil }
        let snap = engine.snapshot(atHostSeconds: CACurrentMediaTime() - displayDelaySeconds)
        guard snap.run == currentRun, let bar = snap.bar else { return nil }
        let cycles = upcomingCycles(after: snap, bar: bar, count: lookaheadCycles)
        return LivePlayhead(tick: Self.playheadTick(of: snap, in: bar), cycles: cycles, passed: cycleTrail.passed,
                            isGap: !bar.isCountIn && bar.isGap, bpm: bar.bpm)
    }

    /// Ticks from the start of the cycle a snapshot is in: negative during the count-in, and past the
    /// cycle's length once the last bar of a run has been played to its end.
    nonisolated static func playheadTick(of snap: PlaybackSnapshot, in bar: BarInfo) -> Double {
        if bar.isCountIn { return snap.tick - Double(bar.ticks) }
        return snap.overrun > 0 ? Double(bar.ticks) + snap.overrun : snap.tick
    }

    /// How much later than the sound a challenge played on the pads is shown: the pads' latency
    /// offset (earlier, when it is negative). A touch is timed exactly, so the offset says how far the
    /// player's sense of the beat is from the app's (earphones that play late). A pad hit is judged
    /// that much earlier than it lands, and on a stage that runs that far behind, a note is on the
    /// judgment line exactly when a hit on it is on time. The microphone's offset is mostly how late
    /// the microphone reports a hit that was on time, so that stage stays with the sound.
    var displayDelaySeconds: Double {
        guard let game, game.mode == .challenge, game.input == .touch else { return 0 }
        return settings.inputOffsetMs / 1000
    }

    /// The cycles the highway draws from `bar` on. The sequencer predicts them with its own rules;
    /// the result is cached per generated bar and configuration because the highway asks every frame.
    private func upcomingCycles(after snap: PlaybackSnapshot, bar: BarInfo, count: Int) -> [CyclePreview] {
        let config = lastSentConfig ?? SequencerConfig()
        let routine = lastSentRoutine ?? []
        let key = PreviewKey(run: snap.run, bar: bar, newest: snap.upcomingBars.last?.startSample,
                             config: config, routine: routine, generation: patternGeneration, count: count)
        if let cached = previewCache, cached.key == key { return cached.cycles }
        // Predictions continue from the newest known bar, so count the pool that bar was generated from.
        let newest = snap.upcomingBars.last ?? bar
        let pool = poolsByGeneration[newest.generation] ?? []
        // A pool sent after that bar takes over from the next generated bar on.
        let pending = patternGeneration != newest.generation
            ? PendingPool(generation: patternGeneration, patternIndex: lastSentPatternIndex,
                          patternCount: poolsByGeneration[patternGeneration]?.count ?? 0)
            : nil
        let planned = bar.upcomingCycles(generated: snap.upcomingBars, config: config, routine: routine,
                                         patternCount: pool.count, pending: pending, count: count)
        var result: [CyclePreview] = []
        for cycle in planned {
            let ids = poolsByGeneration[cycle.generation] ?? []
            let id = ids.indices.contains(cycle.patternIndex) ? ids[cycle.patternIndex] : nil
            // Calibration clicks aren't a library rudiment; the preview keeps showing the selection.
            guard let rudiment = id.flatMap(library.rudiment(id:)) ?? selectedRudiment else { break }
            result.append(CyclePreview(cycle: cycle.cycle, rudiment: rudiment, flipped: cycle.flipped, isGap: cycle.isGap))
        }
        previewCache = (key, result)
        // During the count-in the first cycle is still a prediction (the lead can be switched before
        // it is generated), so nothing is remembered yet.
        cycleTrail.advance(run: snap.run, to: bar.isCountIn ? nil : result.first, bpm: bar.bpm)
        return result
    }

    private struct PreviewKey: Equatable {
        var run: Int
        var bar: BarInfo
        var newest: Int64?
        var config: SequencerConfig
        var routine: [RoutineStepPlan]
        var generation: Int
        var count: Int
    }

    @ObservationIgnored private var previewCache: (key: PreviewKey, cycles: [CyclePreview])?
    @ObservationIgnored private var cycleTrail = CycleTrail()

    /// Call after the saved library was loaded late (see `UserLibrary.retryLoadIfBlocked`): the
    /// starting tempo was taken from the empty library.
    func libraryDidLoad() {
        guard !isPlaying, let rudiment = selectedRudiment else { return }
        bpm = library.stats(for: rudiment.id).lastBPM ?? rudiment.defaultTempo
    }

    /// Call after a routine was edited so a selected routine picks up the change.
    func routineDidChange(id: String) {
        guard selectedRoutine?.id == id else { return }
        if isPlaying { stop() }
        pushPatterns()
    }

    /// Call after a custom rudiment was edited so playback picks up the new pattern.
    func rudimentDidChange(id: String) {
        guard id == selectedID else { return }
        if gameMode == .challenge { stop() }
        pushPatterns()
    }

    func ladderTarget(for rudiment: Rudiment) -> Int {
        let cleared = library.stats(for: rudiment.id).ladderBPM
        return min(Int(SequencerCore.maxBPM), cleared.map { $0 + Self.ladderStep } ?? rudiment.defaultTempo)
    }

    func challengeCycles(for rudiment: Rudiment) -> Int {
        max(2, Int((Double(Self.challengeBeats) / Double(rudiment.beats)).rounded(.up)))
    }

    func startChallenge(bpm: Int? = nil) {
        guard selectedRudiment != nil else { return }
        stop()
        if let bpm { self.bpm = bpm }
        challengeResult = nil
        beginGame(.challenge, input: settings.challengeInput)
    }

    func startCalibration(input: ChallengeInput? = nil) {
        stop()
        calibrationResult = nil
        beginGame(.calibration, input: input ?? settings.challengeInput)
    }

    private func beginGame(_ mode: GameMode, input: ChallengeInput) {
        guard input == .microphone else {
            startGame(mode, input: input)
            return
        }
        switch MicrophonePermission.current {
        case .granted:
            startGame(mode, input: input)
        case .denied:
            audioError = String(localized: "마이크 권한이 꺼져 있어요. 설정 앱 > Rudimo에서 마이크를 허용하거나, 챌린지 입력을 '화면 패드'로 바꿔 주세요.")
        case .undetermined:
            let token = UUID()
            pendingStart = token
            Task {
                let granted = await MicrophonePermission.request()
                // The user may have dismissed the screen or started something else meanwhile.
                guard pendingStart == token else { return }
                pendingStart = nil
                if granted {
                    startGame(mode, input: input)
                } else {
                    audioError = String(localized: "마이크 권한이 없어 마이크 판정을 사용할 수 없어요.")
                }
            }
        }
    }

    private func startGame(_ mode: GameMode, input: ChallengeInput) {
        let microphone = input == .microphone ? MicrophoneOptions(echoCancellation: settings.micEchoCancellation) : nil
        let engine = makeEngineIfNeeded(microphone: microphone)
        gameMicrophone = microphone
        let session = GameSession(mode: mode, input: input, sampleRate: engine.sampleRate,
                                  rudiment: mode == .challenge ? selectedRudiment : nil, bpm: bpm)
        game = session
        hud = session.hud
        micLevel = 0
        gameMode = mode
        play()
        guard isPlaying else {
            // Nothing could start: don't leave a game waiting for notes that never come.
            stop()
            return
        }
        guard input == .microphone else { return }
        do {
            try engine.startMicrophone(sensitivity: settings.micSensitivity,
                                       clusterGap: microphoneClusterGap()) { [weak self] events in
                self?.handleMicrophone(events)
            }
        } catch {
            stop()
            audioError = String(localized: "마이크를 시작할 수 없어요. (\(error.localizedDescription))")
        }
    }

    /// A pad tap. `timestamp` uses the host clock (`UITouch.timestamp` / `CACurrentMediaTime`).
    func padTap(_ hand: Hand, timestamp: TimeInterval = CACurrentMediaTime()) {
        padHits[hand, default: 0] += 1
        lastPadTap[hand] = timestamp
        guard hud.input == .touch else { return }
        // Calibration stays silent: hearing their own late tap would pull the player off the click.
        if gameMode == .challenge, isPlaying, settings.gameSounds { engine?.play(.pad(hand)) }
        judgeHit(hand: hand, hostSeconds: timestamp - settings.inputOffsetMs / 1000)
    }

    /// A result-screen effect, when game sounds are on. Builds a plain playback engine if the game's
    /// (microphone) engine was released.
    func playGameSound(_ sound: GameSound) {
        guard settings.gameSounds else { return }
        let engine = isPlaying ? engine : makeEngineIfNeeded(microphone: nil)
        engine?.play(sound)
    }

    /// Lets the notation legend sound out one symbol.
    func previewStroke(_ stroke: Stroke) {
        let engine = isPlaying ? engine : makeEngineIfNeeded(microphone: nil)
        engine?.preview(stroke)
    }

    /// What a foot pedal (or a key mapped to one) does.
    func perform(_ action: PedalAction) {
        // A challenge or the latency calibration owns the transport.
        guard gameMode == nil else { return }
        switch action {
        case .none: break
        case .playStop: togglePlay()
        case .tempoUp: nudgeTempo(1)
        case .tempoDown: nudgeTempo(-1)
        case .tempoUp5: nudgeTempo(5)
        case .tempoDown5: nudgeTempo(-5)
        case .tapTempo: tapTempo()
        case .nextRudiment: selectAdjacentRudiment(1)
        case .previousRudiment: selectAdjacentRudiment(-1)
        case .flip: flipped.toggle()
        }
    }

    /// Steps through the library in its listed order, wrapping around. Does nothing while a routine is
    /// selected, since a routine sets its own rudiments.
    func selectAdjacentRudiment(_ offset: Int) {
        guard selectedRoutine == nil, gameMode == nil,
              let id = Self.adjacentID(in: library.allRudiments.map(\.id), from: selectedID, offset: offset)
        else { return }
        selectedID = id
    }

    /// The id `offset` places away from `current`, wrapping around; from no selection, the first or last.
    nonisolated static func adjacentID(in ids: [String], from current: String?, offset: Int) -> String? {
        guard !ids.isEmpty else { return nil }
        let index = ids.firstIndex { $0 == current } ?? (offset > 0 ? -1 : 0)
        return ids[((index + offset) % ids.count + ids.count) % ids.count]
    }

    /// Merge window for microphone hits: just under half the shortest note spacing of the pattern
    /// at this tempo, so grace notes still merge but fast doubles and 32nds stay separate.
    func microphoneClusterGap() -> Double {
        // Calibration plays quarter-note clicks, not the selected rudiment.
        guard gameMode != .calibration else { return 0.45 * 60 / Double(Self.calibrationBPM) }
        guard let spacing = shortestStrokeSpacing() else { return 0.036 }
        return 0.45 * spacing
    }

    /// Shortest time in seconds between two strokes of the selected rudiment at this tempo, including
    /// the gap from the last stroke round to the first (nil without at least two strokes).
    private func shortestStrokeSpacing() -> Double? {
        guard let rudiment = selectedRudiment, rudiment.strokes.count > 1 else { return nil }
        let ticks = rudiment.strokes.map(\.tick)
        var shortest = rudiment.totalTicks - ticks.last! + ticks.first!   // wrap-around gap
        for (a, b) in zip(ticks, ticks.dropFirst()) { shortest = min(shortest, b - a) }
        let secondsPerTick = 60 / (Double(bpm) * Double(Timing.ticksPerBeat))
        return Double(max(1, shortest)) * secondsPerTick
    }

    private func handleMicrophone(_ events: MicrophoneEvents) {
        guard gameMode != nil, hud.input == .microphone else { return }
        // The tap delivers ~94 buffers a second; the meter doesn't need more than ~30 updates.
        let now = CACurrentMediaTime()
        if now - lastMicLevelUpdate >= 1.0 / 30 {
            lastMicLevelUpdate = now
            if events.level != micLevel { micLevel = events.level }
        }
        for host in events.hitHostTimes {
            judgeHit(hand: nil, hostSeconds: host - settings.micOffsetMs / 1000)
        }
    }

    private func judgeHit(hand: Hand?, hostSeconds: Double) {
        guard let engine, isPlaying, var session = game else { return }
        session.add(currentExpected(from: engine))
        session.hit(hand: hand, atSample: engine.musicalSample(atHostSeconds: hostSeconds), hostTime: CACurrentMediaTime())
        update(session)
    }

    /// Stores the session and publishes its HUD when it changed.
    private func update(_ session: GameSession) {
        game = session
        if session.hud != hud { hud = session.hud }
    }

    private func finishGame() {
        guard var session = game else { return }
        if let engine {
            session.add(currentExpected(from: engine))
        }
        let result = session.result(minimumCalibrationTaps: Self.calibrationClicks / 2)
        let input = session.input
        // stop() credits the run's practice time; the result counts that XP as earned by the run too.
        let xpBefore = library.xp
        stop()
        switch result {
        case .challenge(var outcome):
            if let rudimentID = outcome.rudimentID {
                library.recordChallenge(rudimentID: rudimentID, outcome: &outcome, microphone: input == .microphone)
                outcome.xpBefore = xpBefore
                outcome.xpEarned = library.xp - xpBefore
            }
            challengeResult = outcome
        case .calibration(let median):
            guard let median else {
                calibrationResult = .some(nil)
                return
            }
            if input == .microphone {
                let offset = min(300, max(-200, (settings.micOffsetMs + median).rounded()))
                settings.micOffsetMs = offset
                calibrationResult = .some(offset)
            } else {
                let offset = min(300, max(-200, (settings.inputOffsetMs + median).rounded()))
                settings.inputOffsetMs = offset
                calibrationResult = .some(offset)
            }
        }
    }

    func play() {
        guard !isPlaying,
              selectedRudiment != nil || settings.random.enabled || activeRoutine != nil || gameMode == .calibration
        else { return }
        let engine = makeEngineIfNeeded(microphone: gameMicrophone)
        if settings.accel.enabled && gameMode == nil && activeRoutine == nil { bpm = settings.accel.startBPM }
        if let routine = activeRoutine {
            // Every step must be playable; otherwise step numbers and completion can't line up.
            guard !routine.steps.isEmpty, routine.missingSteps(using: library.rudiment(id:)).isEmpty else {
                audioError = String(localized: "이 루틴에 삭제된 루디먼트가 있어요. 루틴을 편집해서 해당 단계를 바꾸거나 지워 주세요.")
                return
            }
            bpm = scaledBPM(routine.steps[0].bpm)
        }
        pushPatterns()
        pushSettings()
        engine.setBPM(Double(gameMode == .calibration ? Self.calibrationBPM : bpm))
        engine.setFlipped(flipped)
        _ = engine.drainExpected()  // Discard anything left over from a previous run.
        do {
            currentRun = try engine.start()
            // Run numbers start over with every engine (one is discarded after a microphone game).
            cycleTrail = CycleTrail()
            soundingLead = nil
        } catch {
            gameMode = nil
            game = nil
            if gameMicrophone != nil || engine.microphone != nil {
                // Don't keep a recording-configured engine around for plain practice.
                gameMicrophone = nil
                discardEngine()
            }
            audioError = String(localized: "오디오를 시작할 수 없어요. 다른 앱이 오디오를 사용 중인지 확인해 주세요. (\(error.localizedDescription))")
            return
        }
        isPlaying = true
        engineStalledSince = nil
        sessionSeconds = 0
        segments.beginSession()
        lastPostureReminder = Date()
        beginSegment()
        updateIdleTimer()
        pollTask = Task { [weak self] in
            while let self, self.isPlaying, !Task.isCancelled {
                self.poll()
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    func stop() {
        gameMode = nil
        game = nil
        lastPadTap = [:]
        gameMicrophone = nil
        pendingStart = nil
        if let engine, engine.microphone != nil {
            // Release the microphone (and its recording indicator) as soon as a mic game ends.
            engine.stopMicrophone()
            engine.stop()
            discardEngine()
        }
        guard isPlaying else { return }
        endSegment()
        // Playback may have been what kept a backgrounded app running; finish the save first.
        library.waitForPendingWrites()
        engine?.stop()
        isPlaying = false
        pollTask?.cancel()
        pollTask = nil
        playback = PlaybackSnapshot()
        showPostureReminder = false
        updateIdleTimer()
        // Today's practice may now skip today's reminder; the streak text changes too.
        PracticeReminder.reschedule(settings: settings, library: library)
    }

    // MARK: Tempo

    func nudgeTempo(_ delta: Int) {
        bpm += delta
    }

    func tapTempo() {
        let now = Date()
        tapTimes = tapTimes.filter { now.timeIntervalSince($0) < 2.5 } + [now]
        guard tapTimes.count >= 2 else { return }
        let intervals = zip(tapTimes.dropFirst(), tapTimes).map { $0.timeIntervalSince($1) }
        let average = intervals.reduce(0, +) / Double(intervals.count)
        if average > 0 { bpm = Int((60 / average).rounded()) }
    }

    func resetToDefaultTempo() {
        if let rudiment = selectedRudiment { bpm = rudiment.defaultTempo }
    }

    func dismissPostureReminder() {
        showPostureReminder = false
        lastPostureReminder = Date()
    }

    // MARK: Engine plumbing

    /// Drops a game start that is still waiting for microphone permission.
    func cancelPendingStart() {
        pendingStart = nil
    }

    /// Headphones or Bluetooth connected/disconnected. Output latency is refreshed by the engine; a
    /// microphone game is stopped because input latency, format and echo path all changed.
    private func handleRouteChange() {
        guard gameMode != nil, hud.input == .microphone else { return }
        stop()
        audioError = String(localized: "오디오 연결이 바뀌어서 마이크 챌린지를 멈췄어요. 다시 시작해 주세요.")
    }

    /// The engine stopped rendering while the screen still says "playing": stop instead of
    /// accumulating silent practice time or leaving a challenge that never finishes.
    private func stopSilentPlayback() {
        guard isPlaying else { return }
        stop()
        audioError = String(localized: "오디오 장치가 바뀌어서 재생을 멈췄어요. 다시 재생해 주세요.")
    }

    private func discardEngine() {
        engine = nil
        lastSentMix = nil
        lastSentConfig = nil
        lastSentRoutine = nil
    }

    func scaledBPM(_ bpm: Int) -> Int {
        min(Int(SequencerCore.maxBPM), max(Int(SequencerCore.minBPM), bpm * settings.routineTempoPercent / 100))
    }

    /// Returns an engine with the requested microphone configuration, rebuilding it if needed
    /// (the audio session category and I/O unit differ between playback-only and microphone use).
    private func makeEngineIfNeeded(microphone: MicrophoneOptions? = nil) -> PracticeEngine {
        if let engine {
            if engine.microphone == microphone { return engine }
            engine.stop()
            discardEngine()
        }
        let engine = PracticeEngine(metronomeSound: settings.metronomeSound, microphone: microphone)
        engine.onInterruption = { [weak self] in self?.stop() }
        engine.onMediaServicesReset = { [weak self] in
            self?.stop()
            // The old graph is unusable; the next play() builds a fresh engine.
            self?.discardEngine()
        }
        engine.onRouteChange = { [weak self] in self?.handleRouteChange() }
        engine.onEngineStopped = { [weak self] in self?.stopSilentPlayback() }
        self.engine = engine
        return engine
    }

    private func pushPatterns() {
        guard let engine else { return }
        let plan = PatternPlan.make(gameMode: gameMode, routine: activeRoutine, random: settings.random.enabled,
                                    randomPool: randomPool, selected: selectedRudiment,
                                    currentID: (isPlaying ? playback.rudimentID : nil) ?? selectedID,
                                    scaledBPM: scaledBPM, rudiment: library.rudiment(id:),
                                    randomIndex: { Int.random(in: 0..<$0) })
        let pool = plan.pool
        // The snapshot doesn't know the random start yet; time accounting needs it.
        randomStartID = settings.random.enabled && gameMode == nil && activeRoutine == nil && pool.indices.contains(plan.index)
            ? pool[plan.index].id : nil
        let ids = pool.map(\.id)
        let poolChanged = ids != poolsByGeneration[patternGeneration]
        patternGeneration += 1
        poolsByGeneration[patternGeneration] = ids
        poolsByGeneration = poolsByGeneration.filter { $0.key > patternGeneration - 4 }
        engine.setPatterns(pool.map(SequencerPattern.init), index: plan.index, generation: patternGeneration,
                           refreshRandom: poolChanged)
        lastSentPatternIndex = plan.index
        if plan.routine != lastSentRoutine {
            engine.setRoutine(plan.routine)
            lastSentRoutine = plan.routine
        }
        if isPlaying, !settings.random.enabled, gameMode == nil, activeRoutine == nil {
            // Selection changed mid-session: account time to the previous rudiment.
            endSegment()
            beginSegment()
        }
    }

    private func pushSettings() {
        guard let engine else { return }
        let settings = self.settings
        let mode = gameMode
        let cycles: Int
        switch mode {
        case .challenge: cycles = selectedRudiment.map(challengeCycles(for:)) ?? 0
        case .calibration: cycles = Self.calibrationClicks
        case nil: cycles = 0
        }
        var mix = MixSettings(settings)
        if mode == .calibration {
            mix.drumOn = false
            mix.metronomeOn = true
            mix.metronomeVolume = max(0.5, mix.metronomeVolume)
            mix.groove = .off
            mix.clickAccents = ClickAccents(levels: [.normal])
            mix.subdivision = .quarters
        }
        // Games run the plain rudiment for a fixed length with a count-in.
        var accel = settings.accel
        if mode != nil { accel.enabled = false }
        let inRoutine = mode == nil && selectedRoutine != nil
        if inRoutine { accel.enabled = false }
        let gap = settings.gapClick
        let config = SequencerConfig(
            autoFlipEvery: mode == nil ? settings.autoFlipEvery : 0,
            accel: accel,
            randomEvery: settings.random.enabled && mode == nil && !inRoutine ? max(1, settings.random.everyCycles) : 0,
            countInBeats: mode == nil ? settings.countInBeats : max(4, settings.countInBeats),
            stopAfterCycles: cycles,
            logExpected: mode != nil,
            gapPlayCycles: gap.enabled && mode != .calibration ? max(1, gap.playCycles) : 0,
            gapMuteCycles: gap.enabled && mode != .calibration ? max(1, gap.muteCycles) : 0,
            gapMutesGuide: gap.mutesGuide)
        if mix != lastSentMix {
            engine.setMix(mix)
            lastSentMix = mix
        }
        if config != lastSentConfig {
            engine.setConfig(config)
            lastSentConfig = config
        }
    }

    private func poll() {
        guard let engine else { return }
        // A configuration change normally restarts the engine within a few milliseconds; only a
        // lasting stall means rendering is gone for good.
        if engine.isEngineRunning {
            engineStalledSince = nil
        } else if let since = engineStalledSince {
            if Date().timeIntervalSince(since) > 1 {
                stopSilentPlayback()
                return
            }
        } else {
            engineStalledSince = Date()
        }
        var snap = engine.snapshot(atHostSeconds: CACurrentMediaTime() - displayDelaySeconds)
        // Until the audio thread has picked up this run's start, its state still describes the last run.
        guard snap.run == currentRun else { return }
        resolveIDs(&snap)
        if var session = game {
            session.add(currentExpected(from: engine))
            // Expire in the same (offset-compensated) time base that taps are judged in.
            // Microphone hits arrive one input buffer (plus detection window) late; wait for them.
            let now = CACurrentMediaTime()
            let delay = session.input == .microphone ? Self.microphoneJudgeDelay : 0
            let offset = session.input == .microphone ? settings.micOffsetMs : settings.inputOffsetMs
            #if DEBUG
            if Self.autoplaysChallenges, session.mode == .challenge {
                autoplay(&session, upTo: engine.musicalSample(atHostSeconds: now - offset / 1000 - delay), hostTime: now)
            }
            #endif
            session.expire(before: engine.musicalSample(atHostSeconds: now - offset / 1000 - delay), hostTime: now)
            update(session)
            if snap.finished, !session.hasPendingNotes {
                finishGame()
                return
            }
        } else if snap.finished, let routine = activeRoutine {
            stop()
            library.recordRoutineCompleted(routine)
            completedRoutine = routine
            return
        }
        if snap.bar != nil, snap.leadAtTheLine != soundingLead { soundingLead = snap.leadAtTheLine }
        let shown = snap.heldAtNote(of: snap.rudimentID.flatMap(library.rudiment(id:)))
        if shown != playback {
            if snap.rudimentID != playback.rudimentID || Int(snap.bpm.rounded()) != segments.bpm {
                if playback.bar != nil, snap.bar?.isCountIn == false {
                    endSegment()
                    beginSegment(rudimentID: snap.rudimentID, bpm: Int(snap.bpm.rounded()))
                }
            }
            // Adopt changes made by the engine itself (tempo ramp, auto-flip), but never overwrite a
            // user edit that simply hasn't reached the next cycle yet: the engine tells the two apart.
            let changes = engine.sequencerChanges(in: snap)
            playback = shown
            applyingSnapshot = true
            if let bpm = changes.bpm { self.bpm = Int(bpm.rounded()) }
            if let flipped = changes.flipped { self.flipped = flipped }
            applyingSnapshot = false
        }
        if let running = segments.segmentSeconds {
            // The clock shows whole seconds; publishing finer values would redraw it every poll.
            let seconds = segments.sessionSeconds.rounded(.down)
            if seconds != sessionSeconds { sessionSeconds = seconds }
            if running >= Self.checkpointSeconds { checkpoint() }
        }
        if settings.postureReminderMinutes > 0, !showPostureReminder, let last = lastPostureReminder,
           Date().timeIntervalSince(last) >= Double(settings.postureReminderMinutes * 60) {
            showPostureReminder = true
            if settings.postureReminderSound {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            }
        }
    }

    private func resolveIDs(_ snap: inout PlaybackSnapshot) {
        let pool = poolsByGeneration[snap.generation] ?? []
        if let index = snap.patternIndex, pool.indices.contains(index) { snap.rudimentID = pool[index] }
        if let next = snap.nextPatternIndex, pool.indices.contains(next) { snap.nextRudimentID = pool[next] }
    }

    private func currentExpected(from engine: PracticeEngine) -> [ExpectedNote] {
        engine.drainExpected().filter { $0.run == currentRun }
    }

    // MARK: Practice time accounting

    private func beginSegment(rudimentID: String? = nil, bpm: Int? = nil) {
        let id: String?
        if gameMode == .calibration {
            id = nil   // Tapping along to clicks isn't practice on a rudiment.
        } else if let rudimentID {
            id = rudimentID
        } else if let routine = activeRoutine {
            // Credit the rudiment being played, not the routine's selection key.
            let step = playback.bar.map { max(0, $0.routineStep) } ?? 0
            id = routine.steps.indices.contains(step) ? routine.steps[step].rudimentID : nil
        } else {
            let random = settings.random.enabled && gameMode == nil
            id = (random ? playback.rudimentID ?? randomStartID : selectedID) ?? selectedID
        }
        segments.begin(rudimentID: id, bpm: bpm ?? self.bpm)
    }

    /// Saves the running segment so a crash or a kill in the background loses at most a minute.
    func checkpoint() {
        guard isPlaying else { return }
        record(segments.checkpoint())
    }

    private func endSegment() {
        record(segments.end())
    }

    private func record(_ segment: PracticeSegments.Finished?) {
        guard let segment, let id = segment.rudimentID else { return }
        library.record(rudimentID: id, seconds: segment.seconds, bpm: segment.bpm,
                       tempoHeldSeconds: segment.tempoHeldSeconds)
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = isPlaying && settings.keepScreenOn
    }
}

#if DEBUG
extension PracticeController {
    /// Launch argument for store screenshots: challenges play themselves, so the stage, combo, fever
    /// and result screens can be captured on a simulator.
    static let autoplaysChallenges = ProcessInfo.processInfo.arguments.contains("-autoplayChallenges")

    /// Hits every pending note that is due by `sample`. Most land within ±14 ms (Perfect); one in
    /// thirteen is 45–48 ms off (Good, with FAST or SLOW; less on fast patterns), so the timing
    /// analysis looks like a person's and the run still ranks S.
    fileprivate func autoplay(_ session: inout GameSession, upTo sample: Double, hostTime: Double) {
        let samplesPerMs = (engine?.sampleRate ?? 48_000) / 1000
        // Fast patterns narrow the windows to the note spacing (also towards notes already judged);
        // stay well inside the narrowest one.
        let limitMs = 0.3 * (shortestStrokeSpacing() ?? .infinity) * 1000
        for note in session.keeper.pending {
            let n = (note.cycle * 31 + note.strokeIndex * 7) % 26
            let offsetMs = min(max(n == 0 ? 48.0 : n == 13 ? -45.0 : Double(n % 13 - 6) * 2.3, -limitMs), limitMs)
            let target = Double(note.time) + offsetMs * samplesPerMs
            guard target <= sample else { continue }
            session.hit(hand: note.hand, atSample: target, hostTime: hostTime)
        }
    }
}
#endif

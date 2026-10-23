import Foundation
import Observation
import QuartzCore
import UIKit
import RudimentAudio

enum GameMode: Equatable {
    /// Rhythm-game run of the selected rudiment with scoring.
    case challenge
    /// Tap along with quarter-note clicks to measure input latency.
    case calibration
}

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
    /// Microphone input level, 0–1 (only with microphone input).
    var micLevel: Float = 0
    /// Increments with every hit the microphone detects.
    var micHits = 0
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

    private(set) var isPlaying = false
    private(set) var playback = PlaybackSnapshot()
    private(set) var sessionSeconds: Double = 0
    private(set) var showPostureReminder = false

    // Game
    private(set) var gameMode: GameMode?
    private(set) var hud = GameHUD()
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

    @ObservationIgnored private var scoreKeeper: ScoreKeeper?
    /// Microphone configuration of the running game; nil for touch input and plain practice.
    @ObservationIgnored private var gameMicrophone: MicrophoneOptions?
    /// Identifies a game start waiting for microphone permission; cleared by `stop()`.
    @ObservationIgnored private var pendingStart: UUID?
    @ObservationIgnored private var challengeRudimentID: String?

    @ObservationIgnored private var engine: PracticeEngine?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    /// When the I/O unit was first seen not rendering during playback (render watchdog).
    @ObservationIgnored private var engineStalledSince: Date?
    @ObservationIgnored private var segmentStart: Date?
    @ObservationIgnored private var segmentRudimentID: String?
    @ObservationIgnored private var segmentBPM = 0
    /// Rudiment the engine was told to start on in random mode (the snapshot doesn't know it yet).
    @ObservationIgnored private var randomStartID: String?
    /// When the current segment's tempo started; checkpoints split segments but not the tempo hold.
    @ObservationIgnored private var segmentTempoSince: Date?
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

    init(library: UserLibrary) {
        self.library = library
        self.settings = PracticeSettings.load()
        let first = RudimentLibrary.all.first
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
        var isGap: Bool
    }

    func livePlayhead(lookaheadCycles: Int = 4) -> LivePlayhead? {
        guard isPlaying, let engine else { return nil }
        var snap = engine.snapshot(atHostSeconds: CACurrentMediaTime())
        guard snap.run == currentRun, let bar = snap.bar else { return nil }
        resolveIDs(&snap)
        let tick = bar.isCountIn ? snap.tick - Double(bar.ticks) : snap.tick
        return LivePlayhead(tick: tick, cycles: upcomingCycles(after: bar, rudimentID: snap.rudimentID, count: lookaheadCycles),
                            isGap: !bar.isCountIn && bar.isGap)
    }

    /// Mirrors the sequencer's per-cycle rules (routine steps, auto-flip, gap click, challenge length)
    /// to predict the next cycles.
    private func upcomingCycles(after bar: BarInfo, rudimentID: String?, count: Int) -> [CyclePreview] {
        let routine = activeRoutine
        var step = bar.isCountIn ? 0 : max(0, bar.routineStep)
        var inStep = bar.isCountIn ? 0 : bar.cycleInStep
        var cycle = bar.isCountIn ? 0 : bar.cycle
        var flipped = bar.flipped
        var rudiment: Rudiment?
        if let routine, routine.steps.indices.contains(step) {
            rudiment = library.rudiment(id: routine.steps[step].rudimentID)
        } else {
            rudiment = rudimentID.flatMap { library.rudiment(id: $0) } ?? selectedRudiment
        }
        let autoFlip = gameMode == nil ? settings.autoFlipEvery : 0
        let gap = settings.gapClick
        let gapPeriod = gap.enabled && gameMode != .calibration ? max(1, gap.playCycles) + max(1, gap.muteCycles) : 0
        let lastChallengeCycle = gameMode == .challenge ? selectedRudiment.map(challengeCycles(for:)) : nil
        // Random mode: the next pick is known (published by the engine); the one after it isn't.
        let randomEvery = settings.random.enabled && gameMode == nil && routine == nil ? max(1, settings.random.everyCycles) : 0
        var onPattern = bar.isCountIn ? 0 : bar.cycleOnPattern
        // Use the successor announced with this very bar: the engine may already have generated later bars.
        let pool = poolsByGeneration[bar.generation] ?? []
        var nextRandom = pool.indices.contains(bar.nextPatternIndex) ? library.rudiment(id: pool[bar.nextPatternIndex]) : nil
        var randomSwitches = 0

        var result: [CyclePreview] = []
        while result.count < count, let current = rudiment {
            if let last = lastChallengeCycle, cycle >= last { break }
            let isGap = gapPeriod > 0 && cycle % gapPeriod >= max(1, gap.playCycles)
            result.append(CyclePreview(rudiment: current, flipped: flipped, isGap: isGap))
            cycle += 1
            if autoFlip > 0, cycle % autoFlip == 0 { flipped.toggle() }
            if randomEvery > 0 {
                onPattern += 1
                if onPattern >= randomEvery {
                    onPattern = 0
                    randomSwitches += 1
                    // Beyond the announced next rudiment the sequence is unknown: stop the preview there.
                    guard randomSwitches == 1, let next = nextRandom else { break }
                    rudiment = next
                    nextRandom = nil
                }
            }
            if let routine {
                inStep += 1
                if inStep >= max(1, routine.steps[step].cycles) {
                    step += 1
                    inStep = 0
                    rudiment = routine.steps.indices.contains(step) ? library.rudiment(id: routine.steps[step].rudimentID) : nil
                }
            }
        }
        return result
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
        challengeRudimentID = selectedID
        beginGame(.challenge)
    }

    func startCalibration() {
        stop()
        calibrationResult = nil
        beginGame(.calibration)
    }

    private func beginGame(_ mode: GameMode) {
        let input = settings.challengeInput
        guard input == .microphone else {
            startGame(mode, input: input)
            return
        }
        switch MicrophonePermission.current {
        case .granted:
            startGame(mode, input: input)
        case .denied:
            audioError = String(localized: "마이크 권한이 꺼져 있어요. 설정 앱 > Rudiment에서 마이크를 허용하거나, 챌린지 입력을 '화면 패드'로 바꿔 주세요.")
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
        var keeper = ScoreKeeper(sampleRate: engine.sampleRate)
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
        scoreKeeper = keeper
        hud = GameHUD()
        hud.input = input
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
        guard hud.input == .touch else { return }
        judgeHit(hand: hand, hostSeconds: timestamp - settings.inputOffsetMs / 1000)
    }

    /// Merge window for microphone hits: just under half the shortest note spacing of the pattern
    /// at this tempo, so grace notes still merge but fast doubles and 32nds stay separate.
    func microphoneClusterGap() -> Double {
        // Calibration plays quarter-note clicks, not the selected rudiment.
        guard gameMode != .calibration else { return 0.45 * 60 / Double(Self.calibrationBPM) }
        guard let rudiment = selectedRudiment, rudiment.strokes.count > 1 else { return 0.036 }
        let ticks = rudiment.strokes.map(\.tick)
        var shortest = rudiment.totalTicks - ticks.last! + ticks.first!   // wrap-around gap
        for (a, b) in zip(ticks, ticks.dropFirst()) { shortest = min(shortest, b - a) }
        let secondsPerTick = 60 / (Double(bpm) * Double(Timing.ticksPerBeat))
        return 0.45 * Double(max(1, shortest)) * secondsPerTick
    }

    private func handleMicrophone(_ events: MicrophoneEvents) {
        guard gameMode != nil, hud.input == .microphone else { return }
        hud.micLevel = events.level
        for host in events.hitHostTimes {
            hud.micHits += 1
            judgeHit(hand: nil, hostSeconds: host - settings.micOffsetMs / 1000)
        }
    }

    private func judgeHit(hand: Hand?, hostSeconds: Double) {
        guard let engine, isPlaying, gameMode != nil, var keeper = scoreKeeper else { return }
        keeper.add(currentExpected(from: engine))
        let judgment = keeper.tap(hand: hand, at: engine.musicalSample(atHostSeconds: hostSeconds))
        scoreKeeper = keeper
        updateHUD(with: judgment)
    }

    private func updateHUD(with judgment: Judgment?) {
        guard let keeper = scoreKeeper else { return }
        hud.score = keeper.score
        hud.combo = keeper.combo
        hud.accuracy = keeper.accuracy
        hud.judged = keeper.judged
        hud.calibrationTaps = keeper.offsetsMs.count
        if let judgment {
            hud.lastJudgment = judgment
            hud.judgmentSerial += 1
        }
    }

    private func finishGame() {
        guard let mode = gameMode, var keeper = scoreKeeper else { return }
        if let engine {
            keeper.add(currentExpected(from: engine))
        }
        _ = keeper.expire(before: .infinity)
        let rudimentID = challengeRudimentID
        let heardBPM = bpm
        let input = hud.input
        stop()
        switch mode {
        case .challenge:
            var outcome = ChallengeOutcome(bpm: heardBPM, accuracy: keeper.accuracy, stars: keeper.stars,
                                           score: keeper.score, maxCombo: keeper.maxCombo, counts: keeper.counts)
            outcome.analysis = TimingAnalysis(taps: keeper.taps,
                                              strokeCount: rudimentID.flatMap { library.rudiment(id: $0) }?.strokes.count ?? 0)
            outcome.microphone = input == .microphone
            outcome.rudimentID = rudimentID
            if let rudimentID {
                library.recordChallenge(rudimentID: rudimentID, outcome: &outcome, microphone: input == .microphone)
            }
            challengeResult = outcome
        case .calibration:
            if keeper.offsetsMs.count >= Self.calibrationClicks / 2, let median = keeper.medianOffsetMs {
                if input == .microphone {
                    let offset = min(300, max(-200, (settings.micOffsetMs + median).rounded()))
                    settings.micOffsetMs = offset
                    calibrationResult = .some(offset)
                    return
                }
                let offset = min(300, max(-200, (settings.inputOffsetMs + median).rounded()))
                settings.inputOffsetMs = offset
                calibrationResult = .some(offset)
            } else {
                calibrationResult = .some(nil)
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
        } catch {
            gameMode = nil
            scoreKeeper = nil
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
        sessionBase = 0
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
        scoreKeeper = nil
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
        engine.onInterruption = { [weak self] in
            MainActor.assumeIsolated { self?.stop() }
        }
        engine.onMediaServicesReset = { [weak self] in
            MainActor.assumeIsolated {
                self?.stop()
                // The old graph is unusable; the next play() builds a fresh engine.
                self?.discardEngine()
            }
        }
        engine.onRouteChange = { [weak self] in
            MainActor.assumeIsolated { self?.handleRouteChange() }
        }
        engine.onEngineStopped = { [weak self] in
            MainActor.assumeIsolated { self?.stopSilentPlayback() }
        }
        self.engine = engine
        return engine
    }

    private func pushPatterns() {
        guard let engine else { return }
        let pool: [Rudiment]
        var index = 0
        randomStartID = nil
        if gameMode == .calibration {
            let quarter = Rudiment(id: "calibration", number: nil, name: "Calibration", category: .warmups,
                                   beats: 1, strokes: [Stroke(tick: 0, hand: .right)])
            pool = [quarter]
        } else if gameMode == .challenge {
            pool = selectedRudiment.map { [$0] } ?? []
        } else if let routine = activeRoutine {
            // Each distinct rudiment once in the pool; steps refer to it by index.
            var unique: [Rudiment] = []
            for step in routine.steps {
                if !unique.contains(where: { $0.id == step.rudimentID }), let rudiment = library.rudiment(id: step.rudimentID) {
                    unique.append(rudiment)
                }
            }
            pool = unique
        } else if settings.random.enabled {
            pool = randomPool.isEmpty ? (selectedRudiment.map { [$0] } ?? []) : randomPool
            if let id = (isPlaying ? playback.rudimentID : nil) ?? selectedID,
               let found = pool.firstIndex(where: { $0.id == id }) {
                index = found
            } else if !pool.isEmpty {
                index = Int.random(in: 0..<pool.count)
            }
            randomStartID = pool.indices.contains(index) ? pool[index].id : nil
        } else {
            pool = selectedRudiment.map { [$0] } ?? []
        }
        let ids = pool.map(\.id)
        let poolChanged = ids != poolsByGeneration[patternGeneration]
        patternGeneration += 1
        poolsByGeneration[patternGeneration] = ids
        poolsByGeneration = poolsByGeneration.filter { $0.key > patternGeneration - 4 }
        engine.setPatterns(pool.map(SequencerPattern.init), index: index, generation: patternGeneration,
                           refreshRandom: poolChanged)
        var plans: [RoutineStepPlan] = []
        if let routine = activeRoutine {
            plans = routine.steps.compactMap { step in
                ids.firstIndex(of: step.rudimentID).map {
                    RoutineStepPlan(patternIndex: $0, cycles: max(1, step.cycles), bpm: Double(scaledBPM(step.bpm)))
                }
            }
        }
        if plans != lastSentRoutine {
            engine.setRoutine(plans)
            lastSentRoutine = plans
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
            mix.groove = .off
            mix.accentFirstBeat = false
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
        var snap = engine.snapshot(atHostSeconds: CACurrentMediaTime())
        // Until the audio thread has picked up this run's start, its state still describes the last run.
        guard snap.run == currentRun else { return }
        resolveIDs(&snap)
        if gameMode != nil, var keeper = scoreKeeper {
            keeper.add(currentExpected(from: engine))
            // Expire in the same (offset-compensated) time base that taps are judged in.
            // Microphone hits arrive one input buffer (plus detection window) late; wait for them.
            let delay = hud.input == .microphone ? Self.microphoneJudgeDelay : 0
            let offset = hud.input == .microphone ? settings.micOffsetMs : settings.inputOffsetMs
            let compensated = engine.musicalSample(atHostSeconds: CACurrentMediaTime() - offset / 1000 - delay)
            let missed = keeper.expire(before: compensated)
            scoreKeeper = keeper
            if gameMode == .challenge {
                updateHUD(with: missed.last)
            }
            if snap.finished, keeper.pending.isEmpty {
                finishGame()
                return
            }
        } else if snap.finished, let routine = activeRoutine {
            stop()
            library.recordRoutineCompleted(routine)
            completedRoutine = routine
            return
        }
        if snap != playback {
            if snap.rudimentID != playback.rudimentID || Int(snap.bpm.rounded()) != segmentBPM {
                if playback.bar != nil, snap.bar?.isCountIn == false {
                    endSegment()
                    beginSegment(rudimentID: snap.rudimentID, bpm: Int(snap.bpm.rounded()))
                }
            }
            // Adopt changes made by the engine itself (tempo ramp, auto-flip), but never
            // overwrite a user edit that simply hasn't reached the next cycle yet.
            let previous = playback
            playback = snap
            applyingSnapshot = true
            if snap.bar != nil, previous.bar != nil, snap.bar?.isCountIn == false {
                if snap.bpm != previous.bpm { bpm = Int(snap.bpm.rounded()) }
                if snap.flipped != previous.flipped { flipped = snap.flipped }
            }
            applyingSnapshot = false
        }
        if let segmentStart {
            sessionSeconds = sessionBase + Date().timeIntervalSince(segmentStart)
            if Date().timeIntervalSince(segmentStart) >= Self.checkpointSeconds { checkpoint() }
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

    @ObservationIgnored private var sessionBase: Double = 0

    private func beginSegment(rudimentID: String? = nil, bpm: Int? = nil, continuing: Bool = false) {
        segmentStart = Date()
        if !continuing { segmentTempoSince = segmentStart }
        if gameMode == .calibration {
            segmentRudimentID = nil   // Tapping along to clicks isn't practice on a rudiment.
        } else if let rudimentID {
            segmentRudimentID = rudimentID
        } else if let routine = activeRoutine {
            // Credit the rudiment being played, not the routine's selection key.
            let step = playback.bar.map { max(0, $0.routineStep) } ?? 0
            segmentRudimentID = routine.steps.indices.contains(step) ? routine.steps[step].rudimentID : nil
        } else {
            let random = settings.random.enabled && gameMode == nil
            segmentRudimentID = (random ? playback.rudimentID ?? randomStartID : selectedID) ?? selectedID
        }
        segmentBPM = bpm ?? self.bpm
    }

    /// Saves the running segment so a crash or a kill in the background loses at most a minute.
    func checkpoint() {
        guard isPlaying, segmentStart != nil else { return }
        let id = segmentRudimentID
        let segmentTempo = segmentBPM
        endSegment()
        beginSegment(rudimentID: id, bpm: segmentTempo, continuing: true)
    }

    private func endSegment() {
        guard let start = segmentStart else { return }
        let seconds = Date().timeIntervalSince(start)
        sessionBase += seconds
        if let id = segmentRudimentID {
            library.record(rudimentID: id, seconds: seconds, bpm: segmentBPM,
                           tempoHeldSeconds: Date().timeIntervalSince(segmentTempoSince ?? start))
        }
        segmentStart = nil
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = isPlaying && settings.keepScreenOn
    }
}

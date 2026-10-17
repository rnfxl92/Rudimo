import Foundation
import Observation
import QuartzCore
import UIKit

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
            if settings.random != oldValue.random {
                pushPatterns()
            }
            pushSettings()
            updateIdleTimer()
        }
    }

    var selectedID: String? {
        didSet {
            guard selectedID != oldValue else { return }
            // A challenge is bound to the rudiment it started with; switching cancels it.
            if gameMode == .challenge { stop() }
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
            guard bpm != oldValue, !applyingSnapshot else { return }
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
    static let ladderStep = 5

    @ObservationIgnored private var scoreKeeper: ScoreKeeper?
    @ObservationIgnored private var challengeRudimentID: String?

    @ObservationIgnored private var engine: PracticeEngine?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var segmentStart: Date?
    @ObservationIgnored private var segmentRudimentID: String?
    @ObservationIgnored private var segmentBPM = 0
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
        let engine = makeEngineIfNeeded()
        var keeper = ScoreKeeper(sampleRate: engine.sampleRate)
        if mode == .calibration {
            keeper.checkHands = false
            keeper.windows.ok = 0.3
        }
        scoreKeeper = keeper
        hud = GameHUD()
        gameMode = mode
        play()
    }

    /// A pad tap. `timestamp` uses the host clock (`UITouch.timestamp` / `CACurrentMediaTime`).
    func padTap(_ hand: Hand, timestamp: TimeInterval = CACurrentMediaTime()) {
        padHits[hand, default: 0] += 1
        guard let engine, isPlaying, gameMode != nil, var keeper = scoreKeeper else { return }
        keeper.add(currentExpected(from: engine))
        let sample = engine.musicalSample(atHostSeconds: timestamp - settings.inputOffsetMs / 1000)
        let judgment = keeper.tap(hand: hand, at: sample)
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
        stop()
        switch mode {
        case .challenge:
            var outcome = ChallengeOutcome(bpm: heardBPM, accuracy: keeper.accuracy, stars: keeper.stars,
                                           score: keeper.score, maxCombo: keeper.maxCombo, counts: keeper.counts)
            if let rudimentID {
                library.recordChallenge(rudimentID: rudimentID, outcome: &outcome)
            }
            challengeResult = outcome
        case .calibration:
            if keeper.offsetsMs.count >= Self.calibrationClicks / 2, let median = keeper.medianOffsetMs {
                let offset = min(300, max(-200, (settings.inputOffsetMs + median).rounded()))
                settings.inputOffsetMs = offset
                calibrationResult = .some(offset)
            } else {
                calibrationResult = .some(nil)
            }
        }
    }

    func play() {
        guard !isPlaying, selectedRudiment != nil || settings.random.enabled else { return }
        let engine = makeEngineIfNeeded()
        if settings.accel.enabled && gameMode == nil { bpm = settings.accel.startBPM }
        pushPatterns()
        pushSettings()
        engine.setBPM(Double(bpm))
        engine.setFlipped(flipped)
        _ = engine.drainExpected()  // Discard anything left over from a previous run.
        do {
            currentRun = try engine.start()
        } catch {
            gameMode = nil
            scoreKeeper = nil
            audioError = "오디오를 시작할 수 없어요. 다른 앱이 오디오를 사용 중인지 확인해 주세요. (\(error.localizedDescription))"
            return
        }
        isPlaying = true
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
        guard isPlaying else { return }
        endSegment()
        engine?.stop()
        isPlaying = false
        pollTask?.cancel()
        pollTask = nil
        playback = PlaybackSnapshot()
        showPostureReminder = false
        updateIdleTimer()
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

    private func makeEngineIfNeeded() -> PracticeEngine {
        if let engine { return engine }
        let engine = PracticeEngine(metronomeSound: settings.metronomeSound)
        engine.onInterruption = { [weak self] in
            MainActor.assumeIsolated { self?.stop() }
        }
        engine.onMediaServicesReset = { [weak self] in
            MainActor.assumeIsolated {
                self?.stop()
                // The old graph is unusable; the next play() builds a fresh engine.
                self?.engine = nil
                self?.lastSentMix = nil
                self?.lastSentConfig = nil
            }
        }
        self.engine = engine
        return engine
    }

    private func pushPatterns() {
        guard let engine else { return }
        let pool: [Rudiment]
        var index = 0
        if gameMode == .calibration {
            let quarter = Rudiment(id: "calibration", number: nil, name: "Calibration", category: .warmups,
                                   beats: 1, strokes: [Stroke(tick: 0, hand: .right)])
            pool = [quarter]
        } else if gameMode == .challenge {
            pool = selectedRudiment.map { [$0] } ?? []
        } else if settings.random.enabled {
            pool = randomPool.isEmpty ? (selectedRudiment.map { [$0] } ?? []) : randomPool
            if let id = (isPlaying ? playback.rudimentID : nil) ?? selectedID,
               let found = pool.firstIndex(where: { $0.id == id }) {
                index = found
            } else if !pool.isEmpty {
                index = Int.random(in: 0..<pool.count)
            }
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
        if isPlaying, !settings.random.enabled, gameMode == nil {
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
        let config = SequencerConfig(
            autoFlipEvery: mode == nil ? settings.autoFlipEvery : 0,
            accel: accel,
            randomEvery: settings.random.enabled && mode == nil ? max(1, settings.random.everyCycles) : 0,
            countInBeats: mode == nil ? settings.countInBeats : max(4, settings.countInBeats),
            stopAfterCycles: cycles,
            logExpected: mode != nil)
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
        var snap = engine.snapshot(atHostSeconds: CACurrentMediaTime())
        // Until the audio thread has picked up this run's start, its state still describes the last run.
        guard snap.run == currentRun else { return }
        resolveIDs(&snap)
        if gameMode != nil, var keeper = scoreKeeper {
            keeper.add(currentExpected(from: engine))
            // Expire in the same (offset-compensated) time base that taps are judged in.
            let compensated = engine.musicalSample(atHostSeconds: CACurrentMediaTime() - settings.inputOffsetMs / 1000)
            let missed = keeper.expire(before: compensated)
            scoreKeeper = keeper
            if gameMode == .challenge {
                updateHUD(with: missed.last)
            }
            if snap.finished, keeper.pending.isEmpty {
                finishGame()
                return
            }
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

    private func beginSegment(rudimentID: String? = nil, bpm: Int? = nil) {
        segmentStart = Date()
        segmentRudimentID = rudimentID ?? (settings.random.enabled ? playback.rudimentID : selectedID) ?? selectedID
        segmentBPM = bpm ?? self.bpm
    }

    private func endSegment() {
        guard let start = segmentStart else { return }
        let seconds = Date().timeIntervalSince(start)
        sessionBase += seconds
        if let id = segmentRudimentID {
            library.record(rudimentID: id, seconds: seconds, bpm: segmentBPM)
        }
        segmentStart = nil
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = isPlaying && settings.keepScreenOn
    }
}

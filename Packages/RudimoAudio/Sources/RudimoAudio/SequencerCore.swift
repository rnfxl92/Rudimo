import Foundation

public struct SequencerPattern: Sendable {
    public var rudimentID: String
    public var beats: Int
    public var strokes: [Stroke]

    public init(rudimentID: String, beats: Int, strokes: [Stroke]) {
        self.rudimentID = rudimentID
        self.beats = beats
        self.strokes = strokes
    }
}

public struct MixSettings: Sendable, Equatable {
    public var drumOn = true
    public var drumVolume: Float = 0.9
    public var metronomeOn = true
    public var metronomeVolume: Float = 0.8
    public var clickAccents = ClickAccents()
    public var subdivision: Subdivision = .quarters
    public var handMode: HandMode = .both
    public var groove: GrooveStyle = .off
    public var backingVolume: Float = 0.7

    public init() {}
}

/// Practice logic settings that change rarely (sent as one message to the audio thread).
public struct SequencerConfig: Sendable, Equatable {
    public var autoFlipEvery = 0
    public var accel = AccelSettings()
    public var randomEvery = 0
    public var countInBeats = 4
    /// Stop generating after this many cycles (0 = play until stopped).
    public var stopAfterCycles = 0
    /// Record expected strokes for scoring. Off during plain practice.
    public var logExpected = false
    /// Gap click: play `gapPlayCycles` cycles normally, then `gapMuteCycles` cycles in silence
    /// (metronome and backing muted) so the player has to keep time alone. 0 disables.
    public var gapPlayCycles = 0
    public var gapMuteCycles = 0
    /// Also mute the drum guide during gap cycles.
    public var gapMutesGuide = true

    public init(autoFlipEvery: Int = 0, accel: AccelSettings = AccelSettings(), randomEvery: Int = 0,
                countInBeats: Int = 4, stopAfterCycles: Int = 0, logExpected: Bool = false,
                gapPlayCycles: Int = 0, gapMuteCycles: Int = 0, gapMutesGuide: Bool = true) {
        self.autoFlipEvery = autoFlipEvery
        self.accel = accel
        self.randomEvery = randomEvery
        self.countInBeats = countInBeats
        self.stopAfterCycles = stopAfterCycles
        self.logExpected = logExpected
        self.gapPlayCycles = gapPlayCycles
        self.gapMuteCycles = gapMuteCycles
        self.gapMutesGuide = gapMutesGuide
    }
}

/// One step of a routine as the sequencer sees it: a pattern-pool index, a length and a tempo.
public struct RoutineStepPlan: Sendable, Equatable {
    public var patternIndex: Int
    public var cycles: Int
    /// Tempo for this step; 0 keeps the current tempo.
    public var bpm: Double

    public init(patternIndex: Int, cycles: Int, bpm: Double) {
        self.patternIndex = patternIndex
        self.cycles = cycles
        self.bpm = bpm
    }
}

/// A stroke the player is expected to play, in musical sample time (what is heard, before latency).
/// Plain data only, so it can cross from the audio thread without reference counting.
public struct ExpectedNote: Sendable, Equatable {
    public var time: Int64
    public var hand: Hand
    public var accent: Bool
    public var strokeIndex: Int
    public var cycle: Int
    public var run = 0
    /// Samples between the first grace note of a flam or drag and this stroke (0 without grace notes).
    public var graceLead: Int64 = 0

    public init(time: Int64, hand: Hand, accent: Bool, strokeIndex: Int, cycle: Int, run: Int = 0,
                graceLead: Int64 = 0) {
        self.time = time
        self.hand = hand
        self.accent = accent
        self.strokeIndex = strokeIndex
        self.cycle = cycle
        self.run = run
        self.graceLead = graceLead
    }
}

/// One generated cycle of the pattern (or the count-in), in absolute sample time.
public struct BarInfo: Sendable, Equatable {
    public var startSample: Int64
    public var samplesPerTick: Double
    public var ticks: Int
    /// Index into the pattern pool of `generation`, or -1.
    public var patternIndex: Int
    public var generation: Int
    public var flipped: Bool
    public var bpm: Double
    public var isCountIn: Bool
    public var cycle: Int
    /// A gap-click cycle (silent metronome).
    public var isGap = false
    /// Routine step index, or -1 outside routines.
    public var routineStep = -1
    /// Completed cycles within the routine step.
    public var cycleInStep = 0
    /// Cycles already played on this pattern before this one (random mode switches when it reaches the limit).
    public var cycleOnPattern = 0
    /// Random mode: the pattern announced to follow this one when the bar was generated (-1 if none).
    public var nextPatternIndex = -1
    /// Cycles played since the last auto-flip, before this one.
    public var cyclesSinceFlip = 0
    /// The numbers of the newest tempo request and the newest lead request applied before this bar
    /// was generated (see `RequestedSettings`). A bar with an older number was made before the newest
    /// request and still carries the value that request replaced.
    public var tempoRevision = 0
    public var leadRevision = 0

    /// The sequencer's counters as they were when this bar was generated.
    var counters: CycleCounters {
        get {
            CycleCounters(cycle: cycle, patternIndex: patternIndex, flipped: flipped, cyclesOnPattern: cycleOnPattern,
                          cyclesSinceFlip: cyclesSinceFlip, routineStep: max(0, routineStep), cyclesInStep: cycleInStep)
        }
        set {
            cycle = newValue.cycle
            patternIndex = newValue.patternIndex
            flipped = newValue.flipped
            cycleOnPattern = newValue.cyclesOnPattern
            cyclesSinceFlip = newValue.cyclesSinceFlip
            cycleInStep = newValue.cyclesInStep
        }
    }

    static let empty = BarInfo(startSample: 0, samplesPerTick: 1, ticks: 0, patternIndex: -1, generation: 0,
                               flipped: false, bpm: 0, isCountIn: false, cycle: 0)
}

/// Per-cycle counters of the sequencer. The audio thread advances them between bars and the
/// main-thread preview advances copies of them, so both follow one set of rules (auto-flip, random
/// changes, routine steps, gap clicks, run length). Plain data only.
struct CycleCounters: Sendable, Equatable {
    var cycle = 0
    var patternIndex = 0
    var flipped = false
    var cyclesOnPattern = 0
    var cyclesSinceFlip = 0
    var routineStep = 0
    var cyclesInStep = 0

    struct Advance {
        /// The routine step entered by this advance, if any.
        var enteredStep: RoutineStepPlan?
        /// Random mode changes pattern now. Only flagged: the audio thread draws the new pattern.
        var randomSwitch = false
    }

    mutating func advance(config: SequencerConfig, routine: [RoutineStepPlan], patternCount: Int) -> Advance {
        cycle += 1
        cyclesOnPattern += 1
        cyclesSinceFlip += 1
        var result = Advance()
        if routine.indices.contains(routineStep) {
            cyclesInStep += 1
            if cyclesInStep >= max(1, routine[routineStep].cycles), routineStep + 1 < routine.count {
                routineStep += 1
                cyclesInStep = 0
                let step = routine[routineStep]
                if step.patternIndex >= 0, step.patternIndex < patternCount { patternIndex = step.patternIndex }
                result.enteredStep = step
            }
        }
        if config.randomEvery > 0, patternCount > 1, cyclesOnPattern >= config.randomEvery {
            cyclesOnPattern = 0
            result.randomSwitch = true
        }
        if config.autoFlipEvery > 0, cyclesSinceFlip >= config.autoFlipEvery {
            flipped.toggle()
            cyclesSinceFlip = 0
        }
        return result
    }

    /// True when this is a silent gap-click cycle.
    func isGap(config: SequencerConfig) -> Bool {
        let play = config.gapPlayCycles
        let mute = config.gapMuteCycles
        guard play > 0, mute > 0 else { return false }
        return cycle % (play + mute) >= play
    }

    /// True when no cycle follows this one (a limited run or the routine's last step is done).
    func isLastCycle(config: SequencerConfig, routine: [RoutineStepPlan]) -> Bool {
        if config.stopAfterCycles > 0 && cycle + 1 >= config.stopAfterCycles { return true }
        guard let last = routine.last, routineStep == routine.count - 1 else { return false }
        return cyclesInStep + 1 >= max(1, last.cycles)
    }
}

/// A pattern pool sent to the audio thread that no generated bar uses yet. The next bar switches to
/// it at `patternIndex`.
public struct PendingPool: Sendable, Equatable {
    public var generation: Int
    public var patternIndex: Int
    public var patternCount: Int

    public init(generation: Int, patternIndex: Int, patternCount: Int) {
        self.generation = generation
        self.patternIndex = patternIndex
        self.patternCount = patternCount
    }
}

/// One cycle as a preview expects it to be heard. `patternIndex` refers to the pool of `generation`.
public struct UpcomingCycle: Sendable, Equatable {
    /// The sequencer's cycle number (what `ExpectedNote.cycle` carries).
    public var cycle: Int
    public var generation: Int
    public var patternIndex: Int
    public var flipped: Bool
    public var isGap: Bool
}

extension BarInfo {
    /// The cycle being heard (unless it is the count-in) and the ones after it, for drawing ahead of
    /// the audio. Bars the audio thread already generated (`generated`, oldest first) are taken as
    /// they are; later ones are predicted with the same counters the audio thread advances. Stops at
    /// the end of a limited run and at the second random change, since only the next pick is known.
    /// `patternCount` is the size of the pool of the newest known bar's generation; `pending` is a
    /// newer pool that predicted bars switch to.
    public func upcomingCycles(generated: [BarInfo], config: SequencerConfig, routine: [RoutineStepPlan],
                               patternCount: Int, pending: PendingPool? = nil, count: Int) -> [UpcomingCycle] {
        func cycle(_ counters: CycleCounters, generation: Int) -> UpcomingCycle {
            UpcomingCycle(cycle: counters.cycle, generation: generation, patternIndex: counters.patternIndex,
                          flipped: counters.flipped, isGap: counters.isGap(config: config))
        }
        let known = ([self] + generated).filter { !$0.isCountIn }
        var result = known.prefix(count).map {
            UpcomingCycle(cycle: $0.cycle, generation: $0.generation, patternIndex: $0.patternIndex, flipped: $0.flipped,
                          isGap: $0.isGap)
        }
        // Predict from the newest known bar; during the count-in, from the counters the run starts with.
        let base = known.last ?? self
        var counters = base.counters
        var nextRandom = base.nextPatternIndex >= 0 ? base.nextPatternIndex : nil
        var generation = base.generation
        var patternCount = patternCount
        // The pending pool applies from the first predicted bar on. Its random successor is
        // re-picked on the audio thread, so it isn't known.
        func adoptPending() {
            guard let pending else { return }
            generation = pending.generation
            patternCount = pending.patternCount
            counters.patternIndex = pending.patternIndex
            nextRandom = nil
        }
        if known.isEmpty {
            adoptPending()
            if result.count < count, patternCount > 0 { result.append(cycle(counters, generation: generation)) }
        }
        var first = !known.isEmpty
        while result.count < count, patternCount > 0, !counters.isLastCycle(config: config, routine: routine) {
            if first {
                // The audio thread swaps in the pool (and its pattern index) before generating the
                // next bar, so before that bar advances the counters.
                adoptPending()
                first = false
            }
            if counters.advance(config: config, routine: routine, patternCount: patternCount).randomSwitch {
                guard let next = nextRandom, next < patternCount else { break }
                counters.patternIndex = next
                nextRandom = nil
            }
            result.append(cycle(counters, generation: generation))
        }
        return result
    }
}

/// The last few generated bars, stored inline (no heap storage) so it can be copied on the audio thread.
/// Eight of them: a challenge is shown behind the sound by the pad's latency offset, and with one-beat
/// bars at a fast tempo the bar on screen is several bars behind the newest one generated.
struct BarWindow: Sendable {
    static let capacity = 8
    private var b0 = BarInfo.empty, b1 = BarInfo.empty, b2 = BarInfo.empty, b3 = BarInfo.empty
    private var b4 = BarInfo.empty, b5 = BarInfo.empty, b6 = BarInfo.empty, b7 = BarInfo.empty
    private var head = 0
    private(set) var count = 0

    private subscript(slot: Int) -> BarInfo {
        get {
            switch slot {
            case 0: b0
            case 1: b1
            case 2: b2
            case 3: b3
            case 4: b4
            case 5: b5
            case 6: b6
            default: b7
            }
        }
        set {
            switch slot {
            case 0: b0 = newValue
            case 1: b1 = newValue
            case 2: b2 = newValue
            case 3: b3 = newValue
            case 4: b4 = newValue
            case 5: b5 = newValue
            case 6: b6 = newValue
            default: b7 = newValue
            }
        }
    }

    mutating func append(_ bar: BarInfo) {
        if count < Self.capacity {
            self[(head + count) % Self.capacity] = bar
            count += 1
        } else {
            self[head] = bar
            head = (head + 1) % Self.capacity
        }
    }

    mutating func removeAll() {
        head = 0
        count = 0
    }

    /// Bars that start after `sample`, oldest first (allocates; main thread only).
    func bars(after sample: Int64) -> [BarInfo] {
        (0..<count).map { self[(head + $0) % Self.capacity] }.filter { $0.startSample > sample }
    }

    /// Newest bar that started at or before `sample`.
    func bar(containing sample: Int64) -> BarInfo? {
        var i = count - 1
        while i >= 0 {
            let bar = self[(head + i) % Self.capacity]
            if bar.startSample <= sample { return bar }
            i -= 1
        }
        return nil
    }
}

public struct PlaybackSnapshot: Sendable, Equatable {
    public var isRunning = false
    public var run = 0
    public var bar: BarInfo?
    /// Position inside `bar`, in ticks.
    public var tick: Double = 0
    /// Ticks since the end of `bar` when it is the last one of a limited run and has been played to
    /// its end; 0 otherwise. `tick` stays inside the bar.
    public var overrun: Double = 0
    public var bpm: Double = 0
    public var flipped = false
    public var generation = 0
    public var patternIndex: Int?
    public var nextPatternIndex: Int?
    /// Filled in by the owner of the pattern pool (the audio thread only knows indices).
    public var rudimentID: String?
    public var nextRudimentID: String?
    public var cycle = 0
    /// Bars already generated after `bar`, oldest first.
    public var upcomingBars: [BarInfo] = []
    /// True once a cycle-limited run has played its last cycle to the end.
    public var finished = false

    public init() {}
}

/// Timing and position state published by the audio thread. Plain data only.
struct PublishedState: Sendable {
    var sampleRate: Double
    var latencySamples: Int64
    var isRunning = false
    var run = 0
    var now: Int64 = 0
    var lastBufferFrames = 0
    var hasRenderHost = false
    var renderHostSeconds: Double = 0
    var renderStartSample: Int64 = 0
    var outputLatencySamples = 0
    var bars = BarWindow()
    var bpm: Double = 80
    var flipped = false
    var generation = 0
    var patternIndex = 0
    var nextPatternIndex = -1
    var cycle = 0
    var finishSample: Int64 = .max

    /// Converts a host clock time (seconds, same base as `CACurrentMediaTime` / `UITouch.timestamp`)
    /// to the musical sample being heard at that moment.
    ///
    /// The render anchor is the host time at which the first sample of the last buffer reaches the
    /// hardware (the render timestamp); `outputLatencySamples` adds the remaining device/route latency.
    func musicalSample(atHostSeconds host: Double) -> Double {
        guard hasRenderHost else {
            return Double(now - Int64(lastBufferFrames) - Int64(outputLatencySamples) - latencySamples)
        }
        let anchor = Double(renderStartSample - Int64(outputLatencySamples) - latencySamples)
        return anchor + (host - renderHostSeconds) * sampleRate
    }

    func snapshot(atHostSeconds host: Double?) -> PlaybackSnapshot {
        var snap = PlaybackSnapshot()
        snap.isRunning = isRunning
        snap.run = run
        snap.cycle = cycle
        snap.generation = generation
        let audible: Int64
        if let host {
            audible = Int64(musicalSample(atHostSeconds: host))
        } else {
            audible = now - Int64(lastBufferFrames) - Int64(outputLatencySamples) - latencySamples
        }
        // Leave room for late taps on the last note before reporting the run as finished.
        snap.finished = isRunning && finishSample != .max && audible >= finishSample + Int64(0.25 * sampleRate)
        if isRunning, let bar = bars.bar(containing: audible) {
            snap.bar = bar
            let tick = Double(audible - bar.startSample) / bar.samplesPerTick
            snap.tick = min(max(0, tick), Double(bar.ticks) - 0.001)
            // Past the end of a bar there is always the next one, except after the last bar of a
            // limited run. What is still on a highway then keeps falling.
            if finishSample != .max, tick > Double(bar.ticks) { snap.overrun = tick - Double(bar.ticks) }
            snap.bpm = bar.bpm
            snap.flipped = bar.flipped
            snap.generation = bar.generation
            snap.patternIndex = bar.patternIndex >= 0 ? bar.patternIndex : nil
            snap.upcomingBars = bars.bars(after: bar.startSample)
        } else {
            snap.bpm = bpm
            snap.flipped = flipped
            snap.patternIndex = patternIndex
        }
        snap.nextPatternIndex = nextPatternIndex >= 0 ? nextPatternIndex : nil
        // Generation runs ahead of playback; report the cycle and successor of the bar being heard.
        if let bar = snap.bar, !bar.isCountIn {
            snap.cycle = bar.cycle
            snap.nextPatternIndex = bar.nextPatternIndex >= 0 ? bar.nextPatternIndex : nil
        }
        return snap
    }
}

/// Sample-accurate sequencer and mixer. Pure Swift (no AVFoundation) so it can be tested offline.
/// All practice logic that must stay in sync with the audio (random changes, auto-flip, tempo ramps)
/// runs here, one cycle ahead of what is heard.
///
/// Real-time rules: once constructed, `render` performs no heap allocation. Every buffer is
/// preallocated with a fixed capacity; events that would overflow are dropped instead.
public struct SequencerCore {
    struct Trigger {
        var time: Int64
        var sound: Int
        var gain: Float
        var pan: Float

        init(time: Int64, sound: Int, gain: Float, pan: Float) {
            self.time = time
            self.sound = sound
            self.gain = gain
            self.pan = pan
        }

        init(time: Int64, sound: SoundID, gain: Float, pan: Float) {
            self.init(time: time, sound: sound.rawValue, gain: gain, pan: pan)
        }
    }

    struct Voice {
        var sound = 0
        var position = 0
        var gainL: Float = 0
        var gainR: Float = 0
        var active = false
    }

    public static let latencySeconds = 0.12
    static let flamGraceSeconds = 0.028
    static let dragGraceSeconds = (0.058, 0.03)
    public static let maxBPM = 240.0
    public static let minBPM = 20.0
    /// Headroom applied to the summed mix before the soft limiter.
    static let masterGain: Float = 0.6
    static let queueCapacity = 2048
    static let voiceCount = 128
    static let expectedCapacity = 2048

    let sampleRate: Double
    var samples: [[Float]]

    // Configuration (applied from messages on the audio thread, or set directly in tests).
    var mix = MixSettings()
    /// Groove resolved off the audio thread; when nil, `mix.groove` is looked up (tests only).
    var grooveData: Groove?
    var patterns: [SequencerPattern] = []
    var generation = 0
    var bpm: Double = 80
    /// Numbers of the newest tempo and lead requests applied; every bar generated from then on
    /// carries them (`BarInfo.tempoRevision`, `.leadRevision`).
    var tempoRevision = 0
    var leadRevision = 0
    var config = SequencerConfig()
    var outputLatencySamples = 0
    /// Steps of the routine being played; empty for normal practice.
    var routine: [RoutineStepPlan] = []

    // Convenience accessors used by tests and by `start`.
    var autoFlipEvery: Int { get { config.autoFlipEvery } set { config.autoFlipEvery = newValue } }
    var accel: AccelSettings { get { config.accel } set { config.accel = newValue } }
    var randomEvery: Int { get { config.randomEvery } set { config.randomEvery = newValue } }
    var countInBeats: Int { get { config.countInBeats } set { config.countInBeats = newValue } }
    var stopAfterCycles: Int { get { config.stopAfterCycles } set { config.stopAfterCycles = newValue } }
    var logExpected: Bool { get { config.logExpected } set { config.logExpected = newValue } }

    private(set) var isRunning = false
    private(set) var run = 0
    private(set) var now: Int64 = 0
    private var counters = CycleCounters()
    var cycle: Int { counters.cycle }
    var patternIndex: Int { get { counters.patternIndex } set { counters.patternIndex = newValue } }
    var flipped: Bool { get { counters.flipped } set { counters.flipped = newValue } }
    private(set) var nextPatternIndex: Int?

    private var lastBufferFrames = 0
    private var nextBarStart: Double = 0
    private var countInPending = 0
    private var hasStartedCycle = false
    private var cyclesSinceTempo = 0
    private var accelDirection = 1.0
    private var beatCounter = 0
    private var generationFinished = false
    private var finishSample: Int64 = .max
    private var renderHostSeconds: Double?
    private var renderStartSample: Int64 = 0
    private var rngState: UInt64 = 0x9E37_79B9_7F4A_7C15
    private var bars = BarWindow()

    // Fixed-capacity storage. `queue[queueHead..<queueEnd]` is sorted by time.
    private var queue: [Trigger]
    private var queueHead = 0
    private var queueEnd = 0
    private var voices: [Voice]
    private var expected: [ExpectedNote]
    private(set) var expectedCount = 0

    init(sampleRate: Double, samples: [[Float]]) {
        self.sampleRate = sampleRate
        self.samples = samples
        queue = Array(repeating: Trigger(time: 0, sound: 0, gain: 0, pan: 0), count: Self.queueCapacity)
        voices = Array(repeating: Voice(), count: Self.voiceCount)
        expected = Array(repeating: ExpectedNote(time: 0, hand: .right, accent: false, strokeIndex: 0, cycle: 0),
                         count: Self.expectedCapacity)
    }

    private var latencySamples: Int64 { Int64(Self.latencySeconds * sampleRate) }

    // MARK: Transport

    mutating func start(seed: UInt64? = nil) {
        if let seed { rngState = seed | 1 }
        run += 1
        isRunning = true
        nextBarStart = Double(now) + 0.02 * sampleRate
        countInPending = countInBeats
        hasStartedCycle = false
        let keep = (patternIndex, flipped)
        counters = CycleCounters()
        (counters.patternIndex, counters.flipped) = keep
        cyclesSinceTempo = 0
        beatCounter = 0
        generationFinished = false
        finishSample = .max
        expectedCount = 0
        bars.removeAll()
        queueHead = 0
        queueEnd = 0
        // A result-screen fanfare must not ring on into the new count-in.
        for i in voices.indices { voices[i].active = false }
        if accel.enabled {
            bpm = Double(accel.startBPM)
            accelDirection = accel.targetBPM >= accel.startBPM ? 1 : -1
        }
        bpm = min(Self.maxBPM, max(Self.minBPM, bpm))
        if let first = routine.first {
            patternIndex = first.patternIndex
            if first.bpm > 0 { bpm = first.bpm }
        }
        if patternIndex >= patterns.count { patternIndex = 0 }
        nextPatternIndex = randomEvery > 0 ? pickRandom(excluding: patternIndex) : nil
    }

    mutating func stop() {
        isRunning = false
        queueHead = 0
        queueEnd = 0
        bars.removeAll()
        expectedCount = 0
        for i in voices.indices { voices[i].active = false }
    }

    /// Starts `sound` `delay` samples into the next rendered buffer (or later), running or not.
    mutating func triggerNow(sound: Int, gain: Float, pan: Float, delay: Int = 0) {
        guard samples.indices.contains(sound) else { return }
        enqueue(Trigger(time: now + Int64(max(0, delay)), sound: sound, gain: gain, pan: pan))
    }

    /// Re-picks the upcoming random rudiment (e.g. after the pool changed).
    mutating func refreshRandomPreview() {
        nextPatternIndex = randomEvery > 0 ? pickRandom(excluding: patternIndex) : nil
    }

    // MARK: Expected notes

    /// Moves logged notes into `destination` without growing it past its capacity.
    /// Notes that don't fit stay here for the next call. Allocation-free.
    mutating func moveExpected(into destination: inout [ExpectedNote]) {
        var moved = 0
        while moved < expectedCount && destination.count < destination.capacity {
            destination.append(expected[moved])
            moved += 1
        }
        guard moved > 0 else { return }
        var i = 0
        while moved + i < expectedCount {
            expected[i] = expected[moved + i]
            i += 1
        }
        expectedCount -= moved
    }

    /// Returns and clears logged notes (allocates; for tests and non-real-time callers).
    mutating func drainExpected() -> [ExpectedNote] {
        let notes = Array(expected[0..<expectedCount])
        expectedCount = 0
        return notes
    }

    // MARK: Published state

    func publishedState() -> PublishedState {
        var state = PublishedState(sampleRate: sampleRate, latencySamples: latencySamples)
        state.isRunning = isRunning
        state.run = run
        state.now = now
        state.lastBufferFrames = lastBufferFrames
        if let renderHostSeconds {
            state.hasRenderHost = true
            state.renderHostSeconds = renderHostSeconds
        }
        state.renderStartSample = renderStartSample
        state.outputLatencySamples = outputLatencySamples
        state.bars = bars
        state.bpm = bpm
        state.flipped = flipped
        state.generation = generation
        state.patternIndex = patternIndex
        state.nextPatternIndex = nextPatternIndex ?? -1
        state.cycle = cycle
        state.finishSample = finishSample
        return state
    }

    func musicalSample(atHostSeconds host: Double) -> Double {
        publishedState().musicalSample(atHostSeconds: host)
    }

    /// Snapshot with rudiment IDs filled from this core's own pool (tests and single-threaded use).
    func snapshot(atHostSeconds host: Double? = nil) -> PlaybackSnapshot {
        var snap = publishedState().snapshot(atHostSeconds: host)
        if snap.generation == generation {
            if let index = snap.patternIndex, patterns.indices.contains(index) {
                snap.rudimentID = patterns[index].rudimentID
            }
            if let next = snap.nextPatternIndex, patterns.indices.contains(next) {
                snap.nextRudimentID = patterns[next].rudimentID
            }
        }
        return snap
    }

    // MARK: Rendering

    mutating func render(frames: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>,
                         hostSeconds: Double? = nil) {
        renderHostSeconds = hostSeconds
        renderStartSample = now
        for i in 0..<frames {
            left[i] = 0
            right[i] = 0
        }
        let end = now + Int64(frames)

        if isRunning {
            let horizon = Double(end + latencySamples) + 0.05 * sampleRate
            var generated = 0
            while !generationFinished && nextBarStart < horizon && generated < 16 {
                appendNextBar()
                generated += 1
            }
        }

        // Render in segments split at trigger times, so voices that finish early in the buffer are
        // free again before later triggers need one.
        var frame = 0
        while frame < frames {
            while queueHead < queueEnd && queue[queueHead].time <= now + Int64(frame) {
                startVoice(queue[queueHead])
                queueHead += 1
            }
            var segmentEnd = frames
            if queueHead < queueEnd {
                segmentEnd = min(frames, max(frame + 1, Int(queue[queueHead].time - now)))
            }
            mixVoices(from: frame, to: segmentEnd, left: left, right: right)
            frame = segmentEnd
        }
        if queueHead == queueEnd {
            queueHead = 0
            queueEnd = 0
        }

        for i in 0..<frames {
            left[i] = Self.softLimit(left[i] * Self.masterGain)
            right[i] = Self.softLimit(right[i] * Self.masterGain)
        }

        now = end
        lastBufferFrames = frames
    }

    private mutating func mixVoices(from start: Int, to end: Int,
                                    left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        for v in voices.indices where voices[v].active {
            var voice = voices[v]
            samples[voice.sound].withUnsafeBufferPointer { buffer in
                var frame = start
                var position = voice.position
                while frame < end && position < buffer.count {
                    let s = buffer[position]
                    left[frame] += s * voice.gainL
                    right[frame] += s * voice.gainR
                    frame += 1
                    position += 1
                }
                voice.position = position
                if position >= buffer.count { voice.active = false }
            }
            voices[v] = voice
        }
    }

    // MARK: Trigger queue

    /// Inserts keeping `queue[queueHead..<queueEnd]` sorted. Drops the event if the queue is full.
    private mutating func enqueue(_ trigger: Trigger) {
        if queueEnd == Self.queueCapacity {
            guard queueHead > 0 else { return }
            // Compact in place.
            var i = 0
            while queueHead + i < queueEnd {
                queue[i] = queue[queueHead + i]
                i += 1
            }
            queueEnd -= queueHead
            queueHead = 0
        }
        var index = queueEnd
        while index > queueHead && queue[index - 1].time > trigger.time {
            queue[index] = queue[index - 1]
            index -= 1
        }
        queue[index] = trigger
        queueEnd += 1
    }

    // MARK: Bar generation

    private mutating func appendNextBar() {
        let barStart = nextBarStart
        let latency = Double(latencySamples)
        var spt = sampleRate * 60.0 / (bpm * Double(Timing.ticksPerBeat))
        var info = BarInfo(startSample: Int64(barStart.rounded()), samplesPerTick: spt, ticks: 0,
                           patternIndex: patterns.isEmpty ? -1 : patternIndex, generation: generation,
                           flipped: flipped, bpm: bpm, isCountIn: false, cycle: cycle)
        info.tempoRevision = tempoRevision
        info.leadRevision = leadRevision
        // The count-in bar carries the starting counters too, so a preview can predict the first cycle.
        info.counters = counters
        info.nextPatternIndex = nextPatternIndex ?? -1

        if countInPending > 0 {
            let beats = countInPending
            countInPending = 0
            let gain = max(0.5, mix.metronomeVolume)
            for beat in 0..<beats {
                let time = Int64((barStart + Double(beat * Timing.ticksPerBeat) * spt + latency).rounded())
                enqueue(Trigger(time: time, sound: beat == 0 ? .metronomeAccent : .metronome, gain: gain, pan: 0))
            }
            info.ticks = beats * Timing.ticksPerBeat
            info.isCountIn = true
        } else if patterns.isEmpty {
            info.ticks = Timing.ticksPerBeat
        } else if hasStartedCycle && counters.isLastCycle(config: config, routine: routine) {
            generationFinished = true
            finishSample = Int64(barStart.rounded())
            return
        } else {
            if hasStartedCycle {
                advanceCycle()
            } else {
                hasStartedCycle = true
            }
            // Tempo may have changed in advanceCycle().
            spt = sampleRate * 60.0 / (bpm * Double(Timing.ticksPerBeat))
            info.samplesPerTick = spt
            info.bpm = bpm
            info.counters = counters
            info.isGap = counters.isGap(config: config)
            info.routineStep = routine.isEmpty ? -1 : counters.routineStep
            info.nextPatternIndex = nextPatternIndex ?? -1
            scheduleCycle(barStart: barStart, samplesPerTick: spt, gap: info.isGap)
            info.ticks = patterns[patternIndex].beats * Timing.ticksPerBeat
        }

        nextBarStart = barStart + Double(info.ticks) * info.samplesPerTick
        bars.append(info)
    }

    private mutating func scheduleCycle(barStart: Double, samplesPerTick spt: Double, gap: Bool) {
        let latency = Double(latencySamples)
        func time(_ tick: Double, offsetSeconds: Double = 0) -> Int64 {
            Int64((barStart + tick * spt + latency - offsetSeconds * sampleRate).rounded())
        }
        let pattern = patterns[patternIndex]
        // Keep the drag inside the previous subdivision at fast tempos.
        let dragScale = max(0.5, min(1, (spt * 3 / sampleRate) / Self.dragGraceSeconds.0))

        if logExpected {
            for (index, stroke) in pattern.strokes.enumerated() where expectedCount < Self.expectedCapacity {
                let graceSeconds: Double
                switch stroke.ornament {
                case .flam: graceSeconds = Self.flamGraceSeconds
                case .drag: graceSeconds = Self.dragGraceSeconds.0 * dragScale
                case .none, .buzz: graceSeconds = 0
                }
                expected[expectedCount] = ExpectedNote(
                    time: Int64((barStart + Double(stroke.tick) * spt).rounded()),
                    hand: flipped ? stroke.hand.flipped : stroke.hand,
                    accent: stroke.accent, strokeIndex: index, cycle: cycle, run: run,
                    graceLead: Int64((graceSeconds * sampleRate).rounded()))
                expectedCount += 1
            }
        }

        if mix.drumOn && !(gap && config.gapMutesGuide) {
            for stroke in pattern.strokes {
                let tick = Double(stroke.tick)
                let hand = flipped ? stroke.hand.flipped : stroke.hand
                if mix.handMode.plays(hand) {
                    let sound: SoundID
                    if stroke.ornament == .buzz {
                        sound = hand == .right ? .buzzRight : .buzzLeft
                    } else {
                        sound = hand == .right ? .snareRight : .snareLeft
                    }
                    let gain = (stroke.accent ? 1.0 : 0.5) * mix.drumVolume
                    enqueue(Trigger(time: time(tick), sound: sound, gain: gain, pan: hand == .right ? 0.3 : -0.3))
                }
                let graceHand = hand.flipped
                guard mix.handMode.plays(graceHand) else { continue }
                let graceSound: SoundID = graceHand == .right ? .snareRight : .snareLeft
                let gracePan: Float = graceHand == .right ? 0.3 : -0.3
                switch stroke.ornament {
                case .flam:
                    enqueue(Trigger(time: time(tick, offsetSeconds: Self.flamGraceSeconds),
                                    sound: graceSound, gain: 0.3 * mix.drumVolume, pan: gracePan))
                case .drag:
                    enqueue(Trigger(time: time(tick, offsetSeconds: Self.dragGraceSeconds.0 * dragScale),
                                    sound: graceSound, gain: 0.27 * mix.drumVolume, pan: gracePan))
                    enqueue(Trigger(time: time(tick, offsetSeconds: Self.dragGraceSeconds.1 * dragScale),
                                    sound: graceSound, gain: 0.27 * mix.drumVolume, pan: gracePan))
                case .none, .buzz:
                    break
                }
            }
        }

        if mix.metronomeOn && !gap {
            let subdivision = mix.subdivision
            // Without a click on the beat itself (offbeat patterns) the offbeats get the plain click.
            let offbeatSound: SoundID = subdivision.clicks(0) ? .metronomeSub : .metronome
            for beat in 0..<pattern.beats {
                let level = mix.clickAccents[mix.clickAccents.barBeat(cycleBeat: beat, beatsBefore: beatCounter)]
                // A muted beat is silent, subdivisions included.
                guard let click = level.click else { continue }
                let beatTick = Double(beat * Timing.ticksPerBeat)
                for slot in 0..<subdivision.slots where subdivision.clicks(slot) {
                    let tick = beatTick + Double(slot * Timing.ticksPerBeat / subdivision.slots)
                    if slot == 0 {
                        enqueue(Trigger(time: time(tick), sound: click.sound, gain: mix.metronomeVolume * click.gain, pan: 0))
                    } else {
                        enqueue(Trigger(time: time(tick), sound: offbeatSound, gain: mix.metronomeVolume * click.gain, pan: 0))
                    }
                }
            }
        }

        if !gap, mix.groove != .off, let groove = grooveData ?? mix.groove.groove {
            scheduleGroove(groove, beats: pattern.beats, barStart: barStart + latency, samplesPerTick: spt)
        }
        beatCounter += pattern.beats
    }

    /// Schedules the backing groove for the beats of this cycle. The groove follows a global beat
    /// counter so it keeps its own bar structure even when the rudiment cycle is 1–3 beats long.
    private mutating func scheduleGroove(_ groove: Groove, beats: Int, barStart: Double, samplesPerTick spt: Double) {
        let volume = mix.backingVolume
        for beat in 0..<beats {
            let globalBeat = beatCounter + beat
            let beatInGroove = globalBeat % groove.beats
            let bar = globalBeat / groove.beats
            let root = groove.progression[bar % groove.progression.count]
            let beatStart = Double(beatInGroove * Timing.ticksPerBeat)
            let beatEnd = beatStart + Double(Timing.ticksPerBeat)
            for hit in groove.hits where hit.tick >= beatStart && hit.tick < beatEnd {
                let tick = Double(beat * Timing.ticksPerBeat) + (hit.tick - beatStart)
                let sound: Int
                var gain = hit.gain * volume
                switch hit.lane {
                case .kick: sound = SoundID.kick.rawValue
                case .hatClosed: sound = SoundID.hatClosed.rawValue; gain *= 0.45
                case .hatOpen: sound = SoundID.hatOpen.rawValue; gain *= 0.4
                case .clap: sound = SoundID.clap.rawValue; gain *= 0.6
                case .bass: sound = SoundID.bass(root + hit.bassInterval); gain *= 0.75
                }
                enqueue(Trigger(time: Int64((barStart + tick * spt).rounded()), sound: sound, gain: gain, pan: 0))
            }
        }
    }

    private mutating func advanceCycle() {
        cyclesSinceTempo += 1
        let advance = counters.advance(config: config, routine: routine, patternCount: patterns.count)
        if let step = advance.enteredStep, step.bpm > 0 { bpm = min(Self.maxBPM, max(Self.minBPM, step.bpm)) }
        if advance.randomSwitch {
            patternIndex = nextPatternIndex ?? pickRandom(excluding: patternIndex) ?? patternIndex
            nextPatternIndex = pickRandom(excluding: patternIndex)
        }
        if accel.enabled, accel.everyCycles > 0, cyclesSinceTempo >= accel.everyCycles {
            cyclesSinceTempo = 0
            stepTempo()
        }
    }

    private mutating func stepTempo() {
        let step = Double(max(1, accel.stepBPM))
        let start = Double(accel.startBPM)
        let target = Double(accel.targetBPM)
        switch accel.mode {
        case .free:
            bpm = min(Self.maxBPM, bpm + step)
        case .toTarget:
            if bpm < target {
                bpm = min(target, bpm + step)
            } else if bpm > target {
                bpm = max(target, bpm - step)
            }
        case .pingPong:
            let low = min(start, target)
            let high = max(start, target)
            bpm += step * accelDirection
            if bpm >= high {
                bpm = high
                accelDirection = -1
            } else if bpm <= low {
                bpm = low
                accelDirection = 1
            }
        }
        bpm = min(Self.maxBPM, max(Self.minBPM, bpm))
    }

    private mutating func pickRandom(excluding current: Int) -> Int? {
        guard patterns.count > 1 else { return nil }
        rngState ^= rngState << 13
        rngState ^= rngState >> 7
        rngState ^= rngState << 17
        let pick = Int(rngState % UInt64(patterns.count - 1))
        return pick >= current ? pick + 1 : pick
    }

    /// Transparent below ±0.5, then bends smoothly towards ±1 instead of hard clipping.
    @inline(__always)
    static func softLimit(_ x: Float) -> Float {
        let a = abs(x)
        guard a > 0.5 else { return x }
        let over = a - 0.5
        let limited = 0.5 + over / (1 + over * 2)
        return x < 0 ? -limited : limited
    }

    private mutating func startVoice(_ trigger: Trigger) {
        var index = -1
        var quietest = Float.greatestFiniteMagnitude
        for i in voices.indices {
            let voice = voices[i]
            guard voice.active else { index = i; break }
            // Steal the voice with the least energy left: peak gain times the unplayed fraction.
            let length = max(1, samples[voice.sound].count)
            let remaining = Float(length - voice.position) / Float(length)
            let energy = max(voice.gainL, voice.gainR) * remaining
            if energy < quietest {
                quietest = energy
                index = i
            }
        }
        guard index >= 0 else { return }
        let pan = max(-1, min(1, trigger.pan))
        voices[index] = Voice(sound: trigger.sound, position: 0,
                              gainL: trigger.gain * min(1, 1 - pan), gainR: trigger.gain * min(1, 1 + pan),
                              active: true)
    }
}

import Foundation

struct SequencerPattern: Sendable {
    var rudimentID: String
    var beats: Int
    var strokes: [Stroke]

    init(_ rudiment: Rudiment) {
        rudimentID = rudiment.id
        beats = rudiment.beats
        strokes = rudiment.strokes
    }
}

struct MixSettings: Sendable, Equatable {
    var drumOn = true
    var drumVolume: Float = 0.9
    var metronomeOn = true
    var metronomeVolume: Float = 0.8
    var accentFirstBeat = true
    var subdivisionClicks = false
    var handMode: HandMode = .both
    var groove: GrooveStyle = .off
    var backingVolume: Float = 0.7

    init() {}

    init(_ settings: PracticeSettings) {
        drumOn = settings.drumSoundOn
        drumVolume = Float(settings.drumVolume)
        metronomeOn = settings.metronomeOn
        metronomeVolume = Float(settings.metronomeVolume)
        accentFirstBeat = settings.accentFirstBeat
        subdivisionClicks = settings.subdivisionClicks
        handMode = settings.handMode
        groove = settings.groove
        backingVolume = Float(settings.backingVolume)
    }
}

/// Practice logic settings that change rarely (sent as one message to the audio thread).
struct SequencerConfig: Sendable, Equatable {
    var autoFlipEvery = 0
    var accel = AccelSettings()
    var randomEvery = 0
    var countInBeats = 4
    /// Stop generating after this many cycles (0 = play until stopped).
    var stopAfterCycles = 0
    /// Record expected strokes for scoring. Off during plain practice.
    var logExpected = false
}

/// A stroke the player is expected to play, in musical sample time (what is heard, before latency).
/// Plain data only, so it can cross from the audio thread without reference counting.
struct ExpectedNote: Sendable, Equatable {
    var time: Int64
    var hand: Hand
    var accent: Bool
    var strokeIndex: Int
    var cycle: Int
    var run = 0
}

/// One generated cycle of the pattern (or the count-in), in absolute sample time.
struct BarInfo: Sendable, Equatable {
    var startSample: Int64
    var samplesPerTick: Double
    var ticks: Int
    /// Index into the pattern pool of `generation`, or -1.
    var patternIndex: Int
    var generation: Int
    var flipped: Bool
    var bpm: Double
    var isCountIn: Bool
    var cycle: Int

    static let empty = BarInfo(startSample: 0, samplesPerTick: 1, ticks: 0, patternIndex: -1, generation: 0,
                               flipped: false, bpm: 0, isCountIn: false, cycle: 0)
}

/// The last few generated bars, stored inline (no heap storage) so it can be copied on the audio thread.
struct BarWindow: Sendable {
    static let capacity = 4
    private var b0 = BarInfo.empty, b1 = BarInfo.empty, b2 = BarInfo.empty, b3 = BarInfo.empty
    private var head = 0
    private(set) var count = 0

    private subscript(slot: Int) -> BarInfo {
        get {
            switch slot {
            case 0: b0
            case 1: b1
            case 2: b2
            default: b3
            }
        }
        set {
            switch slot {
            case 0: b0 = newValue
            case 1: b1 = newValue
            case 2: b2 = newValue
            default: b3 = newValue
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

struct PlaybackSnapshot: Sendable, Equatable {
    var isRunning = false
    var run = 0
    var bar: BarInfo?
    /// Position inside `bar`, in ticks.
    var tick: Double = 0
    var bpm: Double = 0
    var flipped = false
    var generation = 0
    var patternIndex: Int?
    var nextPatternIndex: Int?
    /// Filled in by the owner of the pattern pool (the audio thread only knows indices).
    var rudimentID: String?
    var nextRudimentID: String?
    var cycle = 0
    /// True once a cycle-limited run has played its last cycle to the end.
    var finished = false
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
            snap.bpm = bar.bpm
            snap.flipped = bar.flipped
            snap.generation = bar.generation
            snap.patternIndex = bar.patternIndex >= 0 ? bar.patternIndex : nil
        } else {
            snap.bpm = bpm
            snap.flipped = flipped
            snap.patternIndex = patternIndex
        }
        snap.nextPatternIndex = nextPatternIndex >= 0 ? nextPatternIndex : nil
        return snap
    }
}

/// Sample-accurate sequencer and mixer. Pure Swift (no AVFoundation) so it can be tested offline.
/// All practice logic that must stay in sync with the audio (random changes, auto-flip, tempo ramps)
/// runs here, one cycle ahead of what is heard.
///
/// Real-time rules: once constructed, `render` performs no heap allocation. Every buffer is
/// preallocated with a fixed capacity; events that would overflow are dropped instead.
struct SequencerCore {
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

    static let latencySeconds = 0.12
    static let flamGraceSeconds = 0.028
    static let dragGraceSeconds = (0.058, 0.03)
    static let maxBPM = 240.0
    static let minBPM = 20.0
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
    var patternIndex = 0
    var generation = 0
    var bpm: Double = 80
    var flipped = false
    var config = SequencerConfig()
    var outputLatencySamples = 0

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
    private(set) var cycle = 0
    private(set) var nextPatternIndex: Int?

    private var lastBufferFrames = 0
    private var nextBarStart: Double = 0
    private var countInPending = 0
    private var hasStartedCycle = false
    private var cyclesOnPattern = 0
    private var cyclesSinceFlip = 0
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
        cyclesOnPattern = 0
        cyclesSinceFlip = 0
        cyclesSinceTempo = 0
        cycle = 0
        beatCounter = 0
        generationFinished = false
        finishSample = .max
        expectedCount = 0
        bars.removeAll()
        queueHead = 0
        queueEnd = 0
        if accel.enabled {
            bpm = Double(accel.startBPM)
            accelDirection = accel.targetBPM >= accel.startBPM ? 1 : -1
        }
        bpm = min(Self.maxBPM, max(Self.minBPM, bpm))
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
        } else if stopAfterCycles > 0 && hasStartedCycle && cycle + 1 >= stopAfterCycles {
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
            info.flipped = flipped
            info.cycle = cycle
            info.patternIndex = patternIndex
            scheduleCycle(barStart: barStart, samplesPerTick: spt)
            info.ticks = patterns[patternIndex].beats * Timing.ticksPerBeat
        }

        nextBarStart = barStart + Double(info.ticks) * info.samplesPerTick
        bars.append(info)
    }

    private mutating func scheduleCycle(barStart: Double, samplesPerTick spt: Double) {
        let latency = Double(latencySamples)
        func time(_ tick: Double, offsetSeconds: Double = 0) -> Int64 {
            Int64((barStart + tick * spt + latency - offsetSeconds * sampleRate).rounded())
        }
        let pattern = patterns[patternIndex]

        if logExpected {
            for (index, stroke) in pattern.strokes.enumerated() where expectedCount < Self.expectedCapacity {
                expected[expectedCount] = ExpectedNote(
                    time: Int64((barStart + Double(stroke.tick) * spt).rounded()),
                    hand: flipped ? stroke.hand.flipped : stroke.hand,
                    accent: stroke.accent, strokeIndex: index, cycle: cycle, run: run)
                expectedCount += 1
            }
        }

        if mix.drumOn {
            let dragScale = max(0.5, min(1, (spt * 3 / sampleRate) / Self.dragGraceSeconds.0))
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
                    // Keep the drag inside the previous subdivision at fast tempos.
                    enqueue(Trigger(time: time(tick, offsetSeconds: Self.dragGraceSeconds.0 * dragScale),
                                    sound: graceSound, gain: 0.27 * mix.drumVolume, pan: gracePan))
                    enqueue(Trigger(time: time(tick, offsetSeconds: Self.dragGraceSeconds.1 * dragScale),
                                    sound: graceSound, gain: 0.27 * mix.drumVolume, pan: gracePan))
                case .none, .buzz:
                    break
                }
            }
        }

        if mix.metronomeOn {
            for beat in 0..<pattern.beats {
                let beatTick = Double(beat * Timing.ticksPerBeat)
                let accent = mix.accentFirstBeat && beat == 0
                enqueue(Trigger(time: time(beatTick), sound: accent ? .metronomeAccent : .metronome,
                                gain: mix.metronomeVolume, pan: 0))
                if mix.subdivisionClicks {
                    enqueue(Trigger(time: time(beatTick + Double(Timing.ticksPerBeat / 2)), sound: .metronomeSub,
                                    gain: mix.metronomeVolume, pan: 0))
                }
            }
        }

        if mix.groove != .off, let groove = grooveData ?? mix.groove.groove {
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
        cycle += 1
        cyclesOnPattern += 1
        cyclesSinceFlip += 1
        cyclesSinceTempo += 1

        if randomEvery > 0, patterns.count > 1, cyclesOnPattern >= randomEvery {
            patternIndex = nextPatternIndex ?? pickRandom(excluding: patternIndex) ?? patternIndex
            nextPatternIndex = pickRandom(excluding: patternIndex)
            cyclesOnPattern = 0
        }
        if autoFlipEvery > 0, cyclesSinceFlip >= autoFlipEvery {
            flipped.toggle()
            cyclesSinceFlip = 0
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

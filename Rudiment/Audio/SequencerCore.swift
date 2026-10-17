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

/// A stroke the player is expected to play, in musical sample time (what is heard, before latency).
struct ExpectedNote: Sendable, Equatable {
    var time: Int64
    var hand: Hand
    var accent: Bool
    var rudimentID: String
    var strokeIndex: Int
    var cycle: Int
}

/// One generated cycle of the pattern (or the count-in), in absolute sample time.
struct BarInfo: Sendable, Equatable {
    var startSample: Int64
    var samplesPerTick: Double
    var ticks: Int
    var rudimentID: String?
    var flipped: Bool
    var bpm: Double
    var isCountIn: Bool
    var cycle: Int
}

struct PlaybackSnapshot: Sendable, Equatable {
    var isRunning = false
    var bar: BarInfo?
    /// Position inside `bar`, in ticks.
    var tick: Double = 0
    var bpm: Double = 0
    var flipped = false
    var rudimentID: String?
    var nextRudimentID: String?
    var cycle = 0
    /// True once a cycle-limited run has played its last cycle to the end.
    var finished = false
}

/// Sample-accurate sequencer and mixer. Pure Swift (no AVFoundation) so it can be tested offline.
/// All practice logic that must stay in sync with the audio (random changes, auto-flip, tempo ramps)
/// runs here, one cycle ahead of what is heard.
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
        var delay = 0
        var gainL: Float = 0
        var gainR: Float = 0
        var active = false
    }

    static let latencySeconds = 0.12
    static let flamGraceSeconds = 0.028
    static let dragGraceSeconds = (0.058, 0.03)
    static let maxBPM = 240.0
    static let minBPM = 20.0

    let sampleRate: Double
    var samples: [[Float]]

    // Configuration, set from the main thread.
    var mix = MixSettings()
    var patterns: [SequencerPattern] = []
    var patternIndex = 0
    var bpm: Double = 80
    var flipped = false
    var autoFlipEvery = 0
    var accel = AccelSettings()
    var randomEvery = 0
    var countInBeats = 4
    var outputLatencySamples = 0
    /// Stop generating after this many cycles (0 = play until stopped).
    var stopAfterCycles = 0

    private(set) var isRunning = false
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
    private var queue: [Trigger] = []
    private var queueHead = 0
    private var voices = [Voice](repeating: Voice(), count: 64)
    private var history: [BarInfo] = []
    private var rngState: UInt64 = 0x9E37_79B9_7F4A_7C15
    private var beatCounter = 0
    private var expectedLog: [ExpectedNote] = []
    private var generationFinished = false
    private var finishSample: Int64 = .max
    private var renderHostSeconds: Double?
    private var renderStartSample: Int64 = 0

    init(sampleRate: Double, samples: [[Float]]) {
        self.sampleRate = sampleRate
        self.samples = samples
        queue.reserveCapacity(1024)
        history.reserveCapacity(8)
        expectedLog.reserveCapacity(512)
    }

    private var latencySamples: Int64 { Int64(Self.latencySeconds * sampleRate) }

    // MARK: Transport

    mutating func start(seed: UInt64? = nil) {
        if let seed { rngState = seed | 1 }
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
        expectedLog.removeAll(keepingCapacity: true)
        history.removeAll(keepingCapacity: true)
        queue.removeAll(keepingCapacity: true)
        queueHead = 0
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
        queue.removeAll(keepingCapacity: true)
        queueHead = 0
        history.removeAll(keepingCapacity: true)
        expectedLog.removeAll(keepingCapacity: true)
        for i in voices.indices { voices[i].active = false }
    }

    /// Returns and clears the strokes generated since the last call.
    mutating func drainExpected() -> [ExpectedNote] {
        defer { expectedLog.removeAll(keepingCapacity: true) }
        return expectedLog
    }

    /// Converts a host clock time (seconds, same base as `CACurrentMediaTime` / `UITouch.timestamp`)
    /// to the musical sample being heard at that moment.
    func musicalSample(atHostSeconds host: Double) -> Double {
        guard let renderHost = renderHostSeconds else {
            return Double(now - Int64(lastBufferFrames) - Int64(outputLatencySamples) - latencySamples)
        }
        let heardAtRender = Double(renderStartSample - Int64(lastBufferFrames) - Int64(outputLatencySamples))
        return heardAtRender + (host - renderHost) * sampleRate - Double(latencySamples)
    }

    /// Re-picks the upcoming random rudiment (e.g. after the pool changed).
    mutating func refreshRandomPreview() {
        nextPatternIndex = randomEvery > 0 ? pickRandom(excluding: patternIndex) : nil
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

        while queueHead < queue.count && queue[queueHead].time < end {
            let trigger = queue[queueHead]
            startVoice(trigger, delay: max(0, Int(trigger.time - now)))
            queueHead += 1
        }
        if queueHead == queue.count {
            queue.removeAll(keepingCapacity: true)
            queueHead = 0
        } else if queueHead > 512 {
            queue.removeFirst(queueHead)
            queueHead = 0
        }

        for v in voices.indices where voices[v].active {
            var voice = voices[v]
            samples[voice.sound].withUnsafeBufferPointer { buffer in
                var frame = voice.delay
                var position = voice.position
                while frame < frames && position < buffer.count {
                    let s = buffer[position]
                    left[frame] += s * voice.gainL
                    right[frame] += s * voice.gainR
                    frame += 1
                    position += 1
                }
                voice.position = position
                voice.delay = max(0, voice.delay - frames)
                if position >= buffer.count { voice.active = false }
            }
            voices[v] = voice
        }

        for i in 0..<frames {
            left[i] = max(-1, min(1, left[i]))
            right[i] = max(-1, min(1, right[i]))
        }

        now = end
        lastBufferFrames = frames
    }

    func snapshot(atHostSeconds host: Double? = nil) -> PlaybackSnapshot {
        var snap = PlaybackSnapshot()
        snap.isRunning = isRunning
        snap.cycle = cycle
        let audible: Int64
        if let host {
            audible = Int64(musicalSample(atHostSeconds: host))
        } else {
            audible = now - Int64(lastBufferFrames) - Int64(outputLatencySamples) - latencySamples
        }
        // Leave room for late taps on the last note before reporting the run as finished.
        snap.finished = isRunning && finishSample != .max && audible >= finishSample + Int64(0.25 * sampleRate)
        if let bar = history.last(where: { $0.startSample <= audible }) {
            snap.bar = bar
            let tick = Double(audible - bar.startSample) / bar.samplesPerTick
            snap.tick = min(max(0, tick), Double(bar.ticks) - 0.001)
            snap.bpm = bar.bpm
            snap.flipped = bar.flipped
            snap.rudimentID = bar.rudimentID
        } else {
            snap.bpm = bpm
            snap.flipped = flipped
            snap.rudimentID = patterns.indices.contains(patternIndex) ? patterns[patternIndex].rudimentID : nil
        }
        if let next = nextPatternIndex, patterns.indices.contains(next) {
            snap.nextRudimentID = patterns[next].rudimentID
        }
        return snap
    }

    // MARK: Bar generation

    private mutating func appendNextBar() {
        let samplesPerTick = sampleRate * 60.0 / (bpm * Double(Timing.ticksPerBeat))
        let barStart = nextBarStart
        let firstNew = queue.count
        let latency = Double(latencySamples)
        func at(_ tick: Double, offsetSeconds: Double = 0) -> Int64 {
            Int64((barStart + tick * samplesPerTick + latency - offsetSeconds * sampleRate).rounded())
        }

        let ticks: Int
        var info = BarInfo(startSample: Int64(barStart.rounded()), samplesPerTick: samplesPerTick, ticks: 0,
                           rudimentID: nil, flipped: flipped, bpm: bpm, isCountIn: false, cycle: cycle)

        if countInPending > 0 {
            let beats = countInPending
            countInPending = 0
            let gain = max(0.5, mix.metronomeVolume)
            for beat in 0..<beats {
                queue.append(Trigger(time: at(Double(beat * Timing.ticksPerBeat)),
                                     sound: beat == 0 ? .metronomeAccent : .metronome, gain: gain, pan: 0))
            }
            ticks = beats * Timing.ticksPerBeat
            info.isCountIn = true
            info.rudimentID = patterns.indices.contains(patternIndex) ? patterns[patternIndex].rudimentID : nil
        } else if patterns.isEmpty {
            ticks = Timing.ticksPerBeat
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
            let spt = sampleRate * 60.0 / (bpm * Double(Timing.ticksPerBeat))
            info.samplesPerTick = spt
            info.bpm = bpm
            info.flipped = flipped
            info.cycle = cycle
            func time(_ tick: Int, offsetSeconds: Double = 0) -> Int64 {
                Int64((barStart + Double(tick) * spt + latency - offsetSeconds * sampleRate).rounded())
            }

            let pattern = patterns[patternIndex]
            info.rudimentID = pattern.rudimentID
            for (index, stroke) in pattern.strokes.enumerated() {
                let musical = Int64((barStart + Double(stroke.tick) * spt).rounded())
                expectedLog.append(ExpectedNote(time: musical, hand: flipped ? stroke.hand.flipped : stroke.hand,
                                                accent: stroke.accent, rudimentID: pattern.rudimentID,
                                                strokeIndex: index, cycle: cycle))
            }
            if expectedLog.count > 4096 { expectedLog.removeFirst(expectedLog.count - 4096) }
            if mix.drumOn {
                for stroke in pattern.strokes {
                    let hand = flipped ? stroke.hand.flipped : stroke.hand
                    let pan: Float = hand == .right ? 0.3 : -0.3
                    if mix.handMode.plays(hand) {
                        let sound: SoundID
                        if stroke.ornament == .buzz {
                            sound = hand == .right ? .buzzRight : .buzzLeft
                        } else {
                            sound = hand == .right ? .snareRight : .snareLeft
                        }
                        let gain = (stroke.accent ? 1.0 : 0.5) * mix.drumVolume
                        queue.append(Trigger(time: time(stroke.tick), sound: sound, gain: gain, pan: pan))
                    }
                    let graceHand = hand.flipped
                    guard mix.handMode.plays(graceHand) else { continue }
                    let graceSound: SoundID = graceHand == .right ? .snareRight : .snareLeft
                    let gracePan: Float = graceHand == .right ? 0.3 : -0.3
                    switch stroke.ornament {
                    case .flam:
                        queue.append(Trigger(time: time(stroke.tick, offsetSeconds: Self.flamGraceSeconds),
                                             sound: graceSound, gain: 0.3 * mix.drumVolume, pan: gracePan))
                    case .drag:
                        // Keep the drag inside the previous subdivision at fast tempos.
                        let scale = min(1, (spt * 3 / sampleRate) / Self.dragGraceSeconds.0)
                        for offset in [Self.dragGraceSeconds.0, Self.dragGraceSeconds.1] {
                            queue.append(Trigger(time: time(stroke.tick, offsetSeconds: offset * max(0.5, scale)),
                                                 sound: graceSound, gain: 0.27 * mix.drumVolume, pan: gracePan))
                        }
                    case .none, .buzz:
                        break
                    }
                }
            }
            if mix.metronomeOn {
                for beat in 0..<pattern.beats {
                    let accent = mix.accentFirstBeat && beat == 0
                    queue.append(Trigger(time: time(beat * Timing.ticksPerBeat),
                                         sound: accent ? .metronomeAccent : .metronome,
                                         gain: mix.metronomeVolume, pan: 0))
                    if mix.subdivisionClicks {
                        queue.append(Trigger(time: time(beat * Timing.ticksPerBeat + Timing.ticksPerBeat / 2),
                                             sound: .metronomeSub, gain: mix.metronomeVolume, pan: 0))
                    }
                }
            }
            if let groove = mix.groove.groove {
                scheduleGroove(groove, beats: pattern.beats) { tick in
                    Int64((barStart + tick * spt + latency).rounded())
                }
            }
            beatCounter += pattern.beats
            ticks = pattern.beats * Timing.ticksPerBeat
        }

        info.ticks = ticks
        nextBarStart = barStart + Double(ticks) * info.samplesPerTick
        if firstNew < queue.count {
            queue[queueHead...].sort { $0.time < $1.time }
        }
        history.append(info)
        if history.count > 8 { history.removeFirst(history.count - 8) }
    }

    /// Schedules the backing groove for the beats of this cycle. The groove follows a global beat
    /// counter so it keeps its own bar structure even when the rudiment cycle is 1–3 beats long.
    private mutating func scheduleGroove(_ groove: Groove, beats: Int, time: (Double) -> Int64) {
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
                queue.append(Trigger(time: time(tick), sound: sound, gain: gain, pan: 0))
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

    private mutating func startVoice(_ trigger: Trigger, delay: Int) {
        let index = voices.firstIndex(where: { !$0.active })
            ?? voices.indices.max(by: { voices[$0].position < voices[$1].position })!
        let pan = max(-1, min(1, trigger.pan))
        voices[index] = Voice(sound: trigger.sound, position: 0, delay: delay,
                              gainL: trigger.gain * min(1, 1 - pan), gainR: trigger.gain * min(1, 1 + pan),
                              active: true)
    }
}

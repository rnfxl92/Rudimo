import AVFoundation
import os

#if os(iOS)

public struct MicrophoneOptions: Equatable, Sendable {
    /// Use the voice-processing I/O unit so the app's own clicks and guide sounds are removed from
    /// the microphone signal when playing through the speaker.
    public var echoCancellation: Bool

    public init(echoCancellation: Bool = true) {
        self.echoCancellation = echoCancellation
    }
}

/// Hits detected by the microphone: host times (seconds) plus the current input level (0–1).
public struct MicrophoneEvents: Sendable {
    public var hitHostTimes: [Double]
    public var level: Float
}

/// Owns the AVAudioEngine. The render callback drives a `SequencerCore` through a `RealtimeBridge`,
/// so the audio thread never waits on the main thread and never allocates.
public final class PracticeEngine: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let bridge: RealtimeBridge
    private var metronomeSound: MetronomeSound
    private var observers: [NSObjectProtocol] = []
    private var runCounter = 0
    private var requests: RequestedSettings
    /// Counts effects played while stopped; only the latest one pauses the engine when it ends.
    private var effectRun = 0
    /// True between `start()` and `stop()`: the sequencer is meant to be audible.
    private var transportRunning = false
    /// Whether the output was headphones (wired or Bluetooth) when last checked.
    private var outputWasPersonal = false
    /// Headphones were removed since playback last started: effects stay quiet instead of going to
    /// the speaker, like the sequencer does.
    private var headphonesRemoved = false
    /// Input and output ports in use since playback started, to tell a real device change from the
    /// route notifications the app causes itself (switching to the microphone category).
    private var routePorts: Set<String> = []
    private var microphoneTap: MicrophoneTap?
    /// What the running microphone detection was started with, to set it up again after the engine
    /// is reconfigured.
    private var microphoneSettings: (sensitivity: Double, clusterGap: Double,
                                     handler: @MainActor @Sendable (MicrophoneEvents) -> Void)?
    public let sampleRate: Double
    /// Non-nil when this engine was built with microphone input. Changing it requires a new engine.
    public let microphone: MicrophoneOptions?

    // The callbacks are main-actor isolated: they are set from the main thread and the notification
    // observers below deliver on the main queue, so the class's `@unchecked Sendable` doesn't cover them.

    /// Called on the main thread when the system interrupts playback (calls, Siri, other apps).
    @MainActor public var onInterruption: (@MainActor () -> Void)?
    /// Called on the main thread after a media-services reset. This engine must be discarded.
    @MainActor public var onMediaServicesReset: (@MainActor () -> Void)?
    /// Called on the main thread when an audio device was connected or disconnected (headphones,
    /// Bluetooth). Not for route changes the app causes itself, such as switching the session category.
    @MainActor public var onRouteChange: (@MainActor () -> Void)?
    /// Called on the main thread when the audio engine stopped during playback and could not be
    /// restarted (e.g. after a device change). Playback has been stopped.
    @MainActor public var onEngineStopped: (@MainActor () -> Void)?

    /// False when the I/O unit is not rendering, even though the sequencer may have been started.
    public var isEngineRunning: Bool { engine.isRunning }

    public init(metronomeSound: MetronomeSound, microphone: MicrophoneOptions? = nil) {
        self.microphone = microphone
        let session = AVAudioSession.sharedInstance()
        if let microphone {
            // .measurement disables the system's own input processing when echo cancellation is off.
            // No .mixWithOthers here: the microphone would score music from other apps as hits.
            try? session.setCategory(.playAndRecord, mode: microphone.echoCancellation ? .default : .measurement,
                                     options: [.defaultToSpeaker, .allowBluetoothA2DP])
        } else {
            try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        }
        try? session.setPreferredIOBufferDuration(0.005)
        try? session.setActive(true)
        if microphone != nil {
            // Enable input now, before the engine first starts: enabling it on a running engine
            // reconfigures the graph and posts a configuration change, which ends the game.
            _ = engine.inputNode
        }
        if microphone?.echoCancellation == true {
            let input = engine.inputNode
            if (try? input.setVoiceProcessingEnabled(true)) != nil {
                // Keep hit dynamics intact and don't duck other apps' audio.
                input.isVoiceProcessingAGCEnabled = false
                input.voiceProcessingOtherAudioDuckingConfiguration =
                    AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min)
            }
        }

        let rate = session.sampleRate > 0 ? session.sampleRate : 48_000
        sampleRate = rate
        self.metronomeSound = metronomeSound
        let core = SequencerCore(sampleRate: rate,
                                 samples: SoundBank.makeSamples(sampleRate: rate, metronome: metronomeSound))
        requests = RequestedSettings(bpm: core.bpm, flipped: core.flipped)
        let bridge = RealtimeBridge(core: core)
        self.bridge = bridge

        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let bufferSeconds = session.ioBufferDuration
        let source = AVAudioSourceNode(format: format) { _, timestamp, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard buffers.count >= 2,
                  let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }
            // The render timestamp is when this buffer reaches the hardware; fall back to "now + one buffer".
            let stamp = timestamp.pointee
            let host = stamp.mFlags.contains(.hostTimeValid)
                ? AVAudioTime.seconds(forHostTime: stamp.mHostTime)
                : AVAudioTime.seconds(forHostTime: mach_absolute_time()) + bufferSeconds
            bridge.render(frames: Int(frameCount), left: left, right: right, hostSeconds: host)
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: session,
                                            queue: .main) { [weak self] note in
            // Read the payload here: the notification itself isn't Sendable.
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            MainActor.assumeIsolated { self?.handleInterruption(type: raw) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification,
                                            object: session, queue: .main) { [weak self] _ in
            // Every audio object is invalid after a reset; the owner must build a new engine.
            MainActor.assumeIsolated { self?.onMediaServicesReset?() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session,
                                            queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated { self?.handleRouteChange(reason: raw) }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleConfigurationChange() }
        })
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        stopMicrophone()
        engine.stop()
    }

    // MARK: Microphone

    /// Starts hit detection on the microphone. `handler` is called on the main thread.
    /// The engine must have been created with `microphone` options and be running.
    public func startMicrophone(sensitivity: Double, clusterGap: Double = 0.036,
                                handler: @escaping @MainActor @Sendable (MicrophoneEvents) -> Void) throws {
        try startMicrophone(sensitivity: sensitivity, clusterGap: clusterGap, continuing: nil, handler: handler)
    }

    private func startMicrophone(sensitivity: Double, clusterGap: Double, continuing detector: OnsetDetector?,
                                 handler: @escaping @MainActor @Sendable (MicrophoneEvents) -> Void) throws {
        guard microphone != nil else { return }
        stopMicrophone()
        if !engine.isRunning { try engine.start() }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw NSError(domain: "Rudimo", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "마이크 입력을 찾을 수 없어요.")])
        }
        let tap = MicrophoneTap(sampleRate: format.sampleRate, sensitivity: sensitivity,
                                inputLatency: AVAudioSession.sharedInstance().inputLatency, detector: detector,
                                handler: handler)
        tap.setClusterGap(clusterGap)
        input.installTap(onBus: 0, bufferSize: 512, format: format) { buffer, time in
            tap.process(buffer, at: time)
        }
        microphoneTap = tap
        microphoneSettings = (sensitivity, clusterGap, handler)
    }

    public func setMicrophoneSensitivity(_ sensitivity: Double) {
        microphoneTap?.setSensitivity(sensitivity)
        microphoneSettings?.sensitivity = sensitivity
    }

    public func stopMicrophone() {
        microphoneSettings = nil
        removeMicrophoneTap()
    }

    private func removeMicrophoneTap() {
        guard microphoneTap != nil else { return }
        engine.inputNode.removeTap(onBus: 0)
        microphoneTap = nil
    }

    // MARK: Transport

    /// Starts the sequencer. Throws if the audio engine could not be started; nothing is playing then.
    /// Returns the run number that snapshots and expected notes of this run will carry.
    @discardableResult
    public func start(seed: UInt64? = nil) throws -> Int {
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(true)
        if !engine.isRunning {
            try engine.start()
        }
        refreshOutputLatency()
        bridge.send(.start(seed: seed))
        transportRunning = true
        outputWasPersonal = Self.outputIsPersonal()
        headphonesRemoved = false
        routePorts = Self.currentPorts()
        runCounter += 1
        return runCounter
    }

    /// Stops the sequencer and pauses the I/O unit, so a stopped app neither burns battery nor keeps
    /// the background audio mode alive with silence.
    public func stop() {
        bridge.send(.stop)
        transportRunning = false
        engine.pause()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Plays a game sound right away. While stopped (the result screen) the I/O unit runs just long
    /// enough to play it, then pauses again.
    public func play(_ sound: GameSound) {
        // Effects stay quiet once headphones came out, like the sequencer does.
        guard transportRunning || !headphonesRemoved else { return }
        fire([(sound.sound, sound.gain, sound.pan, 0)], seconds: sound.seconds)
    }

    /// Plays one stroke the way the sequencer would: its grace notes from the other hand first, then the
    /// stroke, louder when accented. For the notation legend; the user asked for it, so it plays even
    /// after headphones came out.
    public func preview(_ stroke: Stroke) {
        let hand = stroke.hand
        let main: SoundID = stroke.ornament == .buzz ? (hand == .right ? .buzzRight : .buzzLeft)
            : (hand == .right ? .snareRight : .snareLeft)
        let pan: Float = hand == .right ? 0.3 : -0.3
        // How long before the stroke each grace note falls, as in `SequencerCore.scheduleCycle`.
        let graces: [(lead: Double, gain: Float)] = switch stroke.ornament {
        case .flam: [(SequencerCore.flamGraceSeconds, 0.3)]
        case .drag: [(SequencerCore.dragGraceSeconds.0, 0.27), (SequencerCore.dragGraceSeconds.1, 0.27)]
        case .none, .buzz: []
        }
        let first = graces.map(\.lead).max() ?? 0
        let graceSound: SoundID = hand.flipped == .right ? .snareRight : .snareLeft
        var hits: [(sound: SoundID, gain: Float, pan: Float, delay: Int)] = graces.map {
            (graceSound, $0.gain * 0.9, -pan, Int(((first - $0.lead) * sampleRate).rounded()))
        }
        hits.append((main, (stroke.accent ? 1 : 0.5) * 0.9, pan, Int((first * sampleRate).rounded())))
        fire(hits, seconds: first + 0.3)
    }

    /// Sends one-shot sounds (sample id, gain, pan, delay in samples). While stopped, the I/O unit runs
    /// for `seconds` plus a margin, unless a later sound or playback starting needs it longer.
    private func fire(_ hits: [(sound: SoundID, gain: Float, pan: Float, delay: Int)], seconds: Double) {
        if !transportRunning {
            try? AVAudioSession.sharedInstance().setActive(true)
            guard engine.isRunning || (try? engine.start()) != nil else { return }
            effectRun += 1
            let run = effectRun
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 0.2) { [weak self] in
                guard let self, run == effectRun, !transportRunning else { return }
                engine.pause()
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
        for hit in hits {
            bridge.send(.trigger(sound: hit.sound.rawValue, gain: hit.gain, pan: hit.pan, delay: hit.delay))
        }
    }

    // MARK: Configuration

    public func setPatterns(_ patterns: [SequencerPattern], index: Int, generation: Int, refreshRandom: Bool) {
        bridge.send(.setPatterns(patterns, index: index, generation: generation, refreshRandom: refreshRandom))
    }

    public func setRoutine(_ steps: [RoutineStepPlan]) {
        bridge.send(.setRoutine(steps))
    }

    public func setMix(_ mix: MixSettings) {
        // Resolve the groove here so the audio thread never touches the lazily built groove table.
        bridge.send(.setMix(mix, mix.groove.groove))
    }

    public func setConfig(_ config: SequencerConfig) {
        bridge.send(.setConfig(config))
    }

    // Tempo and lead requests are numbered in the order they are made, and the same order must reach
    // the audio thread: these three stay on the main actor.

    @MainActor public func setBPM(_ bpm: Double) {
        bridge.send(.setBPM(bpm, revision: requests.ask(bpm: bpm)))
    }

    @MainActor public func setFlipped(_ flipped: Bool) {
        bridge.send(.setFlipped(flipped, revision: requests.ask(flipped: flipped)))
    }

    /// The tempo and the lead the sequencer has changed by itself (a tempo ramp, a routine step,
    /// auto-flip) as of the bar heard in `snapshot`; nil for a setting that is still as it was asked
    /// for. Each change is reported once.
    @MainActor public func sequencerChanges(in snapshot: PlaybackSnapshot) -> (bpm: Double?, flipped: Bool?) {
        requests.changes(heardIn: snapshot)
    }

    public func setMetronomeSound(_ sound: MetronomeSound) {
        guard sound != metronomeSound else { return }
        metronomeSound = sound
        let metro = SoundBank.metronomeSamples(sampleRate: sampleRate, sound: sound)
        bridge.send(.setSample(index: SoundID.metronome.rawValue, samples: metro.normal))
        bridge.send(.setSample(index: SoundID.metronomeAccent.rawValue, samples: metro.accent))
        bridge.send(.setSample(index: SoundID.metronomeSub.rawValue, samples: metro.sub))
    }

    // MARK: State

    public func snapshot(atHostSeconds host: Double? = nil) -> PlaybackSnapshot {
        bridge.publishedState().snapshot(atHostSeconds: host)
    }

    public func musicalSample(atHostSeconds host: Double) -> Double {
        bridge.publishedState().musicalSample(atHostSeconds: host)
    }

    public func drainExpected() -> [ExpectedNote] {
        bridge.drainExpected()
    }

    private func refreshOutputLatency() {
        bridge.send(.setOutputLatency(Int(AVAudioSession.sharedInstance().outputLatency * sampleRate)))
    }

    @MainActor private func handleInterruption(type raw: UInt?) {
        guard let raw, let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            stop()
            onInterruption?()
        case .ended:
            // Playback was stopped when the interruption began; the user restarts it explicitly.
            break
        @unknown default:
            break
        }
    }

    @MainActor private func handleRouteChange(reason raw: UInt?) {
        refreshOutputLatency()
        let reason = raw.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
        // Starting a microphone game switches the category, which is reported as a route change too.
        // Only a change of the devices in use since playback started (any reason) should end a game.
        let ports = Self.currentPorts()
        let devicesChanged = transportRunning && reason != .categoryChange && ports != routePorts
        routePorts = ports
        if devicesChanged || reason == .newDeviceAvailable || reason == .oldDeviceUnavailable {
            onRouteChange?()
        }
        let wasPersonal = outputWasPersonal
        outputWasPersonal = Self.outputIsPersonal()
        if reason == .oldDeviceUnavailable || (wasPersonal && !outputWasPersonal) {
            headphonesRemoved = true
            // An effect may be sounding right now; the next effect would start it again.
            if !transportRunning, engine.isRunning { engine.pause() }
        }
        // Unplugged headphones: stop like other audio apps instead of carrying on through the speaker.
        guard transportRunning,
              reason == .oldDeviceUnavailable || (wasPersonal && !outputWasPersonal)
        else { return }
        stop()
        onEngineStopped?()
    }

    /// AVAudioEngine stops itself when the hardware format changes (e.g. AirPods with another sample
    /// rate). Restart it so playback continues; the source node keeps its format and the mixer converts.
    @MainActor private func handleConfigurationChange() {
        refreshOutputLatency()
        guard transportRunning else { return }
        let wasPersonal = outputWasPersonal
        outputWasPersonal = Self.outputIsPersonal()
        // Headphones gone (this can arrive before the route change): don't restart into the speaker.
        if !(wasPersonal && !outputWasPersonal), restartAfterConfigurationChange() { return }
        stop()
        onEngineStopped?()
    }

    /// Restarts the engine after a configuration change. A microphone engine gets one right after it
    /// starts, while the hardware settles on its formats; its tap is installed again for the new input
    /// format, since the old one no longer matches. Returns false if the engine couldn't continue.
    @MainActor private func restartAfterConfigurationChange() -> Bool {
        let settings = microphoneSettings
        let detector = microphoneTap?.detector
        removeMicrophoneTap()
        do {
            // Start unconditionally: `isRunning` can still read true while the notification is delivered.
            try engine.start()
            if let settings {
                try startMicrophone(sensitivity: settings.sensitivity, clusterGap: settings.clusterGap,
                                    continuing: detector, handler: settings.handler)
            }
            return true
        } catch {
            microphoneSettings = nil
            return false
        }
    }

    private static func currentPorts() -> Set<String> {
        let route = AVAudioSession.sharedInstance().currentRoute
        return Set((route.inputs + route.outputs).map { "\($0.portType.rawValue):\($0.uid)" })
    }

    private static func outputIsPersonal() -> Bool {
        let personal: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { personal.contains($0.portType) }
    }
}

/// Runs the onset detector on microphone buffers (on AVAudioEngine's tap thread, not the render
/// thread) and forwards hits with exact host timestamps to the main thread.
private final class MicrophoneTap: @unchecked Sendable {
    private struct State {
        var detector: OnsetDetector
        /// Detector sample index and host time of the first sample of the latest buffer.
        var anchorSample: Int64 = 0
        var anchorHost: Double = 0
    }

    private let state: OSAllocatedUnfairLock<State>
    private let inputLatency: Double
    private let sampleRate: Double
    private let handler: @MainActor @Sendable (MicrophoneEvents) -> Void

    /// `detector` continues an earlier tap's detection (same sample rate) instead of starting a new one,
    /// which would ignore hits while it warms up.
    init(sampleRate: Double, sensitivity: Double, inputLatency: Double, detector: OnsetDetector? = nil,
         handler: @escaping @MainActor @Sendable (MicrophoneEvents) -> Void) {
        self.sampleRate = sampleRate
        self.inputLatency = inputLatency
        self.handler = handler
        let detector = detector.flatMap { $0.sampleRate == sampleRate ? $0 : nil }
            ?? OnsetDetector(sampleRate: sampleRate, sensitivity: sensitivity)
        state = OSAllocatedUnfairLock(uncheckedState: State(detector: detector))
    }

    var detector: OnsetDetector {
        state.withLockUnchecked { $0.detector }
    }

    func setSensitivity(_ value: Double) {
        state.withLockUnchecked { $0.detector.sensitivity = value }
    }

    func setClusterGap(_ seconds: Double) {
        state.withLockUnchecked { $0.detector.clusterGapSeconds = seconds }
    }

    func process(_ buffer: AVAudioPCMBuffer, at time: AVAudioTime) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        let frames = Int(buffer.frameLength)
        // Host time when the first sample of this buffer was captured at the microphone.
        let bufferHost = time.isHostTimeValid
            ? AVAudioTime.seconds(forHostTime: time.hostTime) - inputLatency
            : AVAudioTime.seconds(forHostTime: mach_absolute_time()) - Double(frames) / sampleRate - inputLatency
        let rate = sampleRate
        let events: MicrophoneEvents = state.withLockUnchecked { state in
            state.anchorSample = state.detector.processed
            state.anchorHost = bufferHost
            let onsets = state.detector.process(UnsafeBufferPointer(start: channel, count: frames))
            let hosts = onsets.map { state.anchorHost + Double($0.sample - state.anchorSample) / rate }
            return MicrophoneEvents(hitHostTimes: hosts, level: state.detector.lastPeak)
        }
        let handler = self.handler
        DispatchQueue.main.async {
            MainActor.assumeIsolated { handler(events) }
        }
    }
}
#endif

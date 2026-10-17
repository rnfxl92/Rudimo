import AVFoundation
import os

/// Owns the AVAudioEngine and feeds it from a `SequencerCore` guarded by an unfair lock.
final class PracticeEngine: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let core: OSAllocatedUnfairLock<SequencerCore>
    private var metronomeSound: MetronomeSound
    let sampleRate: Double

    /// Called on the main thread when the system interrupts playback (calls, Siri, other apps).
    var onInterruption: (() -> Void)?

    init(metronomeSound: MetronomeSound) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setPreferredIOBufferDuration(0.005)
        try? session.setActive(true)

        let rate = session.sampleRate > 0 ? session.sampleRate : 48_000
        sampleRate = rate
        self.metronomeSound = metronomeSound
        core = OSAllocatedUnfairLock(uncheckedState: SequencerCore(
            sampleRate: rate,
            samples: SoundBank.makeSamples(sampleRate: rate, metronome: metronomeSound)))

        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let core = self.core
        let source = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard buffers.count >= 2,
                  let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }
            let host = AVAudioTime.seconds(forHostTime: mach_absolute_time())
            core.withLockUnchecked { $0.render(frames: Int(frameCount), left: left, right: right, hostSeconds: host) }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)

        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] note in
            self?.handleInterruption(note)
        }
        center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: .main) { [weak self] _ in
            self?.stop()
            self?.onInterruption?()
        }
    }

    func start() {
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(true)
        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                print("Audio engine failed to start: \(error)")
            }
        }
        let latency = Int((session.outputLatency + session.ioBufferDuration) * sampleRate)
        core.withLockUnchecked {
            $0.outputLatencySamples = latency
            $0.start()
        }
    }

    func stop() {
        core.withLockUnchecked { $0.stop() }
    }

    func update(_ body: (inout SequencerCore) -> Void) {
        core.withLockUnchecked { body(&$0) }
    }

    func snapshot(atHostSeconds host: Double? = nil) -> PlaybackSnapshot {
        core.withLockUnchecked { $0.snapshot(atHostSeconds: host) }
    }

    func drainExpected() -> [ExpectedNote] {
        core.withLockUnchecked { $0.drainExpected() }
    }

    func musicalSample(atHostSeconds host: Double) -> Double {
        core.withLockUnchecked { $0.musicalSample(atHostSeconds: host) }
    }

    func setMetronomeSound(_ sound: MetronomeSound) {
        guard sound != metronomeSound else { return }
        metronomeSound = sound
        let metro = SoundBank.metronomeSamples(sampleRate: sampleRate, sound: sound)
        core.withLockUnchecked {
            $0.samples[SoundID.metronome.rawValue] = metro.normal
            $0.samples[SoundID.metronomeAccent.rawValue] = metro.accent
            $0.samples[SoundID.metronomeSub.rawValue] = metro.sub
        }
    }

    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            stop()
            onInterruption?()
        case .ended:
            try? AVAudioSession.sharedInstance().setActive(true)
            if !engine.isRunning { try? engine.start() }
        @unknown default:
            break
        }
    }
}

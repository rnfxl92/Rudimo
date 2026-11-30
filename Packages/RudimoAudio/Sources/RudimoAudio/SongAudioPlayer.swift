import AVFoundation

#if os(iOS)
/// A stage's backing track, four count-in clicks and live snare share one output clock.
@MainActor
public final class SongAudioPlayer {
    public let duration: TimeInterval

    private let file: AVAudioFile
    private let engine = AVAudioEngine()
    private let track = AVAudioPlayerNode()
    private let countIn = AVAudioPlayerNode()
    private let leftPad = AVAudioPlayerNode()
    private let rightPad = AVAudioPlayerNode()
    private let leftSnare: AVAudioPCMBuffer
    private let rightSnare: AVAudioPCMBuffer
    private let click: AVAudioPCMBuffer
    private let firstClick: AVAudioPCMBuffer
    private var startHost: TimeInterval?
    private var fileDelay: TimeInterval = 0
    private var ownsSession = false

    public init(url: URL) throws {
        file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let rate = format.sampleRate
        guard file.length > 0, rate > 0, (1...2).contains(format.channelCount),
              let mono = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        duration = Double(file.length) / rate
        leftSnare = try Self.buffer(SoundBank.snare(sampleRate: rate, hand: .left), format: mono)
        rightSnare = try Self.buffer(SoundBank.snare(sampleRate: rate, hand: .right), format: mono)
        let clicks = SoundBank.metronomeSamples(sampleRate: rate, sound: .woodblock)
        click = try Self.buffer(clicks.normal, format: mono)
        firstClick = try Self.buffer(clicks.accent, format: mono)

        for node in [track, countIn, leftPad, rightPad] {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: node === track ? format : mono)
        }
        track.volume = 0.78
        countIn.volume = 0.55
        leftPad.pan = -0.35
        rightPad.pan = 0.35
    }

    deinit {
        if ownsSession {
            engine.stop()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    public var isRunning: Bool {
        ownsSession && engine.isRunning
    }

    /// The tutorial can sound either pad before the music or count-in starts.
    public func preparePads() throws {
        if ownsSession, engine.isRunning { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setPreferredIOBufferDuration(0.005)
        try session.setActive(true)
        ownsSession = true
        do {
            engine.prepare()
            try engine.start()
            leftPad.play()
            rightPad.play()
        } catch {
            stop()
            throw error
        }
    }

    /// The four clicks end on the first charted downbeat, including any recorded pickup.
    public func start(beatDuration: TimeInterval, firstBeat: TimeInterval) throws {
        stop()
        let rate = file.processingFormat.sampleRate
        guard beatDuration > 0, (4 * beatDuration * rate) < Double(Int64.max),
              (0..<duration).contains(firstBeat) else {
            throw CocoaError(.coderInvalidValue)
        }
        try preparePads()
        // Schedule both nodes on the same output clock so the last click and downbeat stay aligned.
        let lead = 4 * beatDuration - firstBeat
        fileDelay = max(0, lead)
        let firstCount = max(0, -lead)
        file.framePosition = 0
        track.scheduleFile(file, at: Self.time(fileDelay, rate: rate), completionHandler: nil)
        for index in 0..<4 {
            let time = Self.time(firstCount + Double(index) * beatDuration, rate: rate)
            countIn.scheduleBuffer(index == 0 ? firstClick : click, at: time, options: [], completionHandler: nil)
        }
        let now = AVAudioTime.seconds(forHostTime: mach_absolute_time())
        let start = now + max(0.1, 3 * AVAudioSession.sharedInstance().ioBufferDuration)
        let when = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: start))
        track.play(at: when)
        countIn.play(at: when)
        startHost = start
    }

    /// Source-file seconds audible at a UIKit touch or Core Animation host timestamp. Negative
    /// positions are the count-in. Re-anchor to rendered samples to follow the device clock.
    public func position(at hostTime: TimeInterval) -> TimeInterval {
        guard let startHost else { return 0 }
        let latency = track.outputPresentationLatency
        if track.isPlaying, let render = track.lastRenderTime, render.isHostTimeValid,
           AVAudioTime.seconds(forHostTime: render.hostTime) >= startHost,
           let player = track.playerTime(forNodeTime: render), player.isSampleTimeValid, player.sampleRate > 0 {
            let elapsed = Double(player.sampleTime) / player.sampleRate
            let sinceRender = hostTime - AVAudioTime.seconds(forHostTime: render.hostTime)
            return elapsed - fileDelay + sinceRender - latency
        }
        return hostTime - startHost - fileDelay - latency
    }

    public func hit(_ hand: Hand, accent: Bool) {
        guard ownsSession, engine.isRunning else { return }
        let node = hand == .left ? leftPad : rightPad
        node.volume = accent ? 0.36 : 0.21
        node.scheduleBuffer(hand == .left ? leftSnare : rightSnare, at: nil,
                            options: .interrupts, completionHandler: nil)
    }

    public func stop() {
        guard ownsSession else { return }
        startHost = nil
        for node in [track, countIn, leftPad, rightPad] { node.stop() }
        engine.stop()
        ownsSession = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func time(_ seconds: TimeInterval, rate: Double) -> AVAudioTime {
        AVAudioTime(sampleTime: AVAudioFramePosition((seconds * rate).rounded()), atRate: rate)
    }

    private static func buffer(_ samples: [Float], format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        guard let length = AVAudioFrameCount(exactly: samples.count),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: length),
              let data = buffer.floatChannelData?[0] else {
            throw CocoaError(.coderInvalidValue)
        }
        buffer.frameLength = length
        data.update(from: samples, count: samples.count)
        return buffer
    }
}
#endif

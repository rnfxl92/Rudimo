import AVFAudio
import Foundation

/// Live stage hits use the same polyphonic one-shot mixer as the practice pads.
@MainActor
final class StageSnare {
    private nonisolated static let sampleRate = 48_000.0

    private struct Takes {
        let indices: Range<Int>
        var nextIndex: Int

        init(_ name: String, count: Int, samples: inout [[Float]]) throws {
            let start = samples.count
            for number in 1...count {
                guard let url = Bundle.module.url(forResource: "\(name)-\(number)", withExtension: "wav",
                                                  subdirectory: "StageSnare") else {
                    throw CocoaError(.fileNoSuchFile)
                }
                let file = try AVAudioFile(forReading: url)
                let format = file.processingFormat
                guard format.channelCount == 1, format.sampleRate == StageSnare.sampleRate,
                      let length = AVAudioFrameCount(exactly: file.length), length > 0,
                      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: length) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                try file.read(into: buffer)
                guard buffer.frameLength == length, let channel = buffer.floatChannelData?[0] else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                samples.append(Array(UnsafeBufferPointer(start: channel, count: Int(length))))
            }
            indices = start..<samples.count
            nextIndex = start
        }

        mutating func next() -> Int {
            let index = nextIndex
            nextIndex = index + 1 == indices.upperBound ? indices.lowerBound : index + 1
            return index
        }
    }

    private var strokes: Takes
    private var accents: Takes
    private var flams: Takes
    private var accentedFlams: Takes
    private let bridge: RealtimeBridge

    init(in engine: AVAudioEngine) throws {
        var samples: [[Float]] = []
        strokes = try Takes("stroke", count: 4, samples: &samples)
        accents = try Takes("accent", count: 4, samples: &samples)
        flams = try Takes("flam", count: 3, samples: &samples)
        accentedFlams = try Takes("flam-accent", count: 3, samples: &samples)
        let bridge = RealtimeBridge(core: SequencerCore(sampleRate: Self.sampleRate, samples: samples))
        self.bridge = bridge
        guard let stereo = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 2) else {
            throw CocoaError(.coderInvalidValue)
        }
        let source = AVAudioSourceNode(format: stereo) { @Sendable _, _, frames, output in
            let channels = UnsafeMutableAudioBufferListPointer(output)
            guard channels.count == 2, let left = channels[0].mData, let right = channels[1].mData else {
                return kAudio_ParamError
            }
            bridge.render(frames: Int(frames), left: left.assumingMemoryBound(to: Float.self),
                          right: right.assumingMemoryBound(to: Float.self), hostSeconds: nil)
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: stereo)
    }

    func hit(_ hand: Hand, accent: Bool, flam: Bool) {
        let sound: Int
        switch (flam, accent) {
        case (false, false): sound = strokes.next()
        case (false, true): sound = accents.next()
        case (true, false): sound = flams.next()
        case (true, true): sound = accentedFlams.next()
        }
        bridge.send(.trigger(sound: sound, gain: 0.65, pan: hand == .left ? -0.04 : 0.04, delay: 0))
    }

    func stop() {
        bridge.send(.stop)
    }
}

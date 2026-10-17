import Foundation

enum SoundID: Int, CaseIterable, Sendable {
    case snareRight, snareLeft, buzzRight, buzzLeft, metronome, metronomeAccent, metronomeSub
}

/// Procedurally synthesized one-shot samples (mono, Float), so the app ships without audio assets.
enum SoundBank {
    static func makeSamples(sampleRate: Double, metronome: MetronomeSound) -> [[Float]] {
        var samples = Array(repeating: [Float](), count: SoundID.allCases.count)
        samples[SoundID.snareRight.rawValue] = snare(sampleRate: sampleRate, seed: 0x1234_5678, pitch: 190)
        samples[SoundID.snareLeft.rawValue] = snare(sampleRate: sampleRate, seed: 0x8765_4321, pitch: 182)
        samples[SoundID.buzzRight.rawValue] = buzz(sampleRate: sampleRate, seed: 0x0BAD_F00D)
        samples[SoundID.buzzLeft.rawValue] = buzz(sampleRate: sampleRate, seed: 0x0DEC_AF00)
        let metro = metronomeSamples(sampleRate: sampleRate, sound: metronome)
        samples[SoundID.metronome.rawValue] = metro.normal
        samples[SoundID.metronomeAccent.rawValue] = metro.accent
        samples[SoundID.metronomeSub.rawValue] = metro.sub
        return samples
    }

    static func metronomeSamples(sampleRate: Double, sound: MetronomeSound) -> (normal: [Float], accent: [Float], sub: [Float]) {
        switch sound {
        case .click:
            return (tone(sampleRate, freqs: [1000], decay: 0.012, length: 0.05),
                    tone(sampleRate, freqs: [1600], decay: 0.014, length: 0.05),
                    scaled(tone(sampleRate, freqs: [800], decay: 0.008, length: 0.04), 0.5))
        case .woodblock:
            return (tone(sampleRate, freqs: [820, 1230, 2460], decay: 0.025, length: 0.12),
                    tone(sampleRate, freqs: [1100, 1650, 3300], decay: 0.028, length: 0.12),
                    scaled(tone(sampleRate, freqs: [700, 1050], decay: 0.018, length: 0.1), 0.5))
        case .beep:
            return (tone(sampleRate, freqs: [880], decay: 0.05, length: 0.08, attack: 0.002),
                    tone(sampleRate, freqs: [1320], decay: 0.05, length: 0.08, attack: 0.002),
                    scaled(tone(sampleRate, freqs: [660], decay: 0.03, length: 0.06, attack: 0.002), 0.5))
        case .hihat:
            return (hat(sampleRate, decay: 0.025, seed: 7),
                    hat(sampleRate, decay: 0.06, seed: 11),
                    scaled(hat(sampleRate, decay: 0.015, seed: 13), 0.5))
        }
    }

    // MARK: - Synthesis

    private struct Noise {
        var state: UInt32
        mutating func next() -> Float {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Float(Int32(bitPattern: state)) / Float(Int32.max)
        }
    }

    private static func snare(sampleRate sr: Double, seed: UInt32, pitch: Double) -> [Float] {
        let count = Int(0.28 * sr)
        var out = [Float](repeating: 0, count: count)
        var noise = Noise(state: seed)
        var lowpass: Float = 0
        var previous: Float = 0
        var phase = 0.0
        for i in 0..<count {
            let t = Double(i) / sr
            let n = noise.next()
            // Simple band-pass: high-pass the noise, then smooth it a little.
            let high = n - previous
            previous = n
            lowpass += 0.55 * (high - lowpass)
            let wires = lowpass * Float(exp(-t / 0.07))
            let freq = pitch * (1 + 0.6 * exp(-t / 0.01))
            phase += 2 * .pi * freq / sr
            let body = Float(sin(phase) * exp(-t / 0.035))
            let stick = n * Float(exp(-t / 0.0025))
            out[i] = 0.85 * wires + 0.55 * body + 0.35 * stick
        }
        return normalized(out, peak: 0.95)
    }

    private static func buzz(sampleRate sr: Double, seed: UInt32) -> [Float] {
        let count = Int(0.2 * sr)
        var out = [Float](repeating: 0, count: count)
        var noise = Noise(state: seed)
        var previous: Float = 0
        var lowpass: Float = 0
        for i in 0..<count {
            let t = Double(i) / sr
            let n = noise.next()
            let high = n - previous
            previous = n
            lowpass += 0.5 * (high - lowpass)
            // Rapid bounces: amplitude modulation around 32 Hz, decaying over the stroke.
            let bounce = pow(0.5 + 0.5 * cos(2 * .pi * 32 * t), 3)
            let env = exp(-t / 0.09) * (0.35 + 0.65 * bounce)
            out[i] = lowpass * Float(env)
        }
        return normalized(out, peak: 0.8)
    }

    private static func tone(_ sr: Double, freqs: [Double], decay: Double, length: Double, attack: Double = 0.0005) -> [Float] {
        let count = Int(length * sr)
        var out = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(i) / sr
            var v = 0.0
            for (k, f) in freqs.enumerated() {
                v += sin(2 * .pi * f * t) / Double(k + 1)
            }
            let env = min(1, t / attack) * exp(-t / decay)
            out[i] = Float(v * env)
        }
        return normalized(out, peak: 0.9)
    }

    private static func hat(_ sr: Double, decay: Double, seed: UInt32) -> [Float] {
        let count = Int((decay * 5) * sr)
        var out = [Float](repeating: 0, count: count)
        var noise = Noise(state: seed)
        var previous: Float = 0
        for i in 0..<count {
            let t = Double(i) / sr
            let n = noise.next()
            out[i] = (n - previous) * Float(exp(-t / decay))
            previous = n
        }
        return normalized(out, peak: 0.8)
    }

    private static func normalized(_ samples: [Float], peak: Float) -> [Float] {
        let maxValue = samples.reduce(Float(0)) { max($0, abs($1)) }
        guard maxValue > 0 else { return samples }
        let gain = peak / maxValue
        return samples.map { $0 * gain }
    }

    private static func scaled(_ samples: [Float], _ gain: Float) -> [Float] {
        samples.map { $0 * gain }
    }
}

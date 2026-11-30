import Foundation

enum SoundID: Int, CaseIterable, Sendable {
    case snareRight, snareLeft, buzzRight, buzzLeft, metronome, metronomeAccent, metronomeSub
    case kick, hatClosed, hatOpen, clap
    case pad, star1, star2, star3, rank, rankTop, fullCombo, levelUp

    /// Bass notes follow the fixed sounds: index `bassBase + semitone` (semitones above E1).
    static let bassBase = allCases.count

    static func bass(_ semitone: Int) -> Int {
        bassBase + min(Groove.bassRange.upperBound, max(Groove.bassRange.lowerBound, semitone))
    }
}

/// One-shot sounds of the challenge game: the player's own pad hits and the result screen's effects.
public enum GameSound: Sendable, Equatable {
    case pad(Hand)
    /// The `index`-th star (0-based) appearing on the result screen; each rings a step higher.
    case star(Int)
    /// The grade landing; `top` adds a bright chord for the best grade.
    case rank(top: Bool)
    case fullCombo
    case levelUp

    var sound: SoundID {
        switch self {
        case .pad: .pad
        case .star(let index): [SoundID.star1, .star2, .star3][min(2, max(0, index))]
        case .rank(let top): top ? .rankTop : .rank
        case .fullCombo: .fullCombo
        case .levelUp: .levelUp
        }
    }

    var gain: Float {
        switch self {
        case .pad: 0.55
        case .star, .rank, .fullCombo, .levelUp: 0.8
        }
    }

    var pan: Float {
        if case .pad(let hand) = self { return hand == .right ? 0.3 : -0.3 }
        return 0
    }

    /// Length of the synthesized sound.
    var seconds: Double {
        switch self {
        case .pad: 0.09
        case .star: 0.6
        case .rank(let top): top ? 1.0 : 0.6
        case .fullCombo: 0.9
        case .levelUp: 0.9
        }
    }
}

/// Procedurally synthesized one-shot samples (mono, Float), so the app ships without audio assets.
enum SoundBank {
    static func makeSamples(sampleRate: Double, metronome: MetronomeSound) -> [[Float]] {
        var samples = Array(repeating: [Float](), count: SoundID.bassBase + Groove.bassRange.count)
        samples[SoundID.snareRight.rawValue] = snare(sampleRate: sampleRate, hand: .right)
        samples[SoundID.snareLeft.rawValue] = snare(sampleRate: sampleRate, hand: .left)
        samples[SoundID.buzzRight.rawValue] = buzz(sampleRate: sampleRate, seed: 0x0BAD_F00D)
        samples[SoundID.buzzLeft.rawValue] = buzz(sampleRate: sampleRate, seed: 0x0DEC_AF00)
        let metro = metronomeSamples(sampleRate: sampleRate, sound: metronome)
        samples[SoundID.metronome.rawValue] = metro.normal
        samples[SoundID.metronomeAccent.rawValue] = metro.accent
        samples[SoundID.metronomeSub.rawValue] = metro.sub
        samples[SoundID.kick.rawValue] = kick(sampleRate: sampleRate)
        samples[SoundID.hatClosed.rawValue] = hat(sampleRate, decay: 0.018, seed: 21)
        samples[SoundID.hatOpen.rawValue] = hat(sampleRate, decay: 0.12, seed: 23)
        samples[SoundID.clap.rawValue] = clap(sampleRate: sampleRate)
        samples[SoundID.pad.rawValue] = pad(sampleRate: sampleRate)
        // Stars ring a rising C major triad; the fanfares stay in the same key.
        for (id, freq) in [(SoundID.star1, 1046.5), (.star2, 1318.5), (.star3, 1568.0)] {
            samples[id.rawValue] = chime(sampleRate, freq: freq)
        }
        samples[SoundID.rank.rawValue] = slam(sampleRate: sampleRate, chord: false)
        samples[SoundID.rankTop.rawValue] = slam(sampleRate: sampleRate, chord: true)
        samples[SoundID.fullCombo.rawValue] = normalized(notes(sampleRate, length: GameSound.fullCombo.seconds, [
            (0, 523.25, 0.12), (0.07, 659.25, 0.12), (0.14, 783.99, 0.12), (0.21, 1046.5, 0.45),
            (0.21, 659.25, 0.45), (0.21, 783.99, 0.45),
        ]), peak: 0.8)
        samples[SoundID.levelUp.rawValue] = normalized(notes(sampleRate, length: GameSound.levelUp.seconds, [
            (0, 783.99, 0.1), (0.06, 1046.5, 0.1), (0.12, 1318.5, 0.1), (0.18, 1568.0, 0.5), (0.18, 2093.0, 0.35),
        ]), peak: 0.8)
        for semitone in Groove.bassRange {
            samples[SoundID.bass(semitone)] = bass(sampleRate: sampleRate, semitone: semitone)
        }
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

    static func snare(sampleRate sr: Double, hand: Hand) -> [Float] {
        let count = Int(0.28 * sr)
        var out = [Float](repeating: 0, count: count)
        var noise = Noise(state: hand == .right ? 0x1234_5678 : 0x8765_4321)
        let pitch: Double = hand == .right ? 190 : 182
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

    private static func kick(sampleRate sr: Double) -> [Float] {
        let count = Int(0.35 * sr)
        var out = [Float](repeating: 0, count: count)
        var phase = 0.0
        for i in 0..<count {
            let t = Double(i) / sr
            let freq = 48 + 90 * exp(-t / 0.03)
            phase += 2 * .pi * freq / sr
            let body = sin(phase) * exp(-t / 0.16)
            let click = sin(2 * .pi * 1800 * t) * exp(-t / 0.002) * 0.3
            out[i] = Float(tanh(1.6 * (body + click)))
        }
        return normalized(out, peak: 0.95)
    }

    /// Hand-clap: a few short noise bursts followed by a short tail.
    private static func clap(sampleRate sr: Double) -> [Float] {
        let count = Int(0.22 * sr)
        var out = [Float](repeating: 0, count: count)
        var noise = Noise(state: 0xC1A9)
        var previous: Float = 0
        var band: Float = 0
        for i in 0..<count {
            let t = Double(i) / sr
            let n = noise.next()
            let high = n - previous
            previous = n
            band += 0.35 * (high - band)
            var env = 0.0
            for burst in [0.0, 0.011, 0.022] where t >= burst {
                env = max(env, exp(-(t - burst) / 0.006))
            }
            if t >= 0.03 { env = max(env, 0.6 * exp(-(t - 0.03) / 0.07)) }
            out[i] = band * Float(env)
        }
        return normalized(out, peak: 0.8)
    }

    /// A rubber practice pad: a short, dull knock without snare wires, so the player's own hits stand
    /// apart from the guide snare.
    private static func pad(sampleRate sr: Double) -> [Float] {
        let count = Int(GameSound.pad(.right).seconds * sr)
        var out = [Float](repeating: 0, count: count)
        var noise = Noise(state: 0x5A0D)
        var previous: Float = 0
        var band: Float = 0
        var phase = 0.0
        for i in 0..<count {
            let t = Double(i) / sr
            let n = noise.next()
            let high = n - previous
            previous = n
            band += 0.3 * (high - band)
            let knock = band * Float(exp(-t / 0.006))
            phase += 2 * .pi * 260 * (1 + 0.5 * exp(-t / 0.004)) / sr
            let body = Float(sin(phase) * exp(-t / 0.018))
            out[i] = 0.9 * knock + 0.6 * body
        }
        return normalized(out, peak: 0.9)
    }

    /// A small bell: inharmonic partials that die away faster the higher they are.
    private static func chime(_ sr: Double, freq: Double) -> [Float] {
        let count = Int(GameSound.star(0).seconds * sr)
        var out = [Float](repeating: 0, count: count)
        let partials: [(ratio: Double, gain: Double, decay: Double)] = [(1, 1, 0.35), (2.76, 0.4, 0.12), (5.4, 0.15, 0.05)]
        for i in 0..<count {
            let t = Double(i) / sr
            var v = 0.0
            for partial in partials {
                v += partial.gain * sin(2 * .pi * freq * partial.ratio * t) * exp(-t / partial.decay)
            }
            out[i] = Float(v * min(1, t / 0.002))
        }
        return normalized(out, peak: 0.7)
    }

    /// The grade landing: a falling boom and a burst of noise, with a bright chord on top for an S.
    private static func slam(sampleRate sr: Double, chord: Bool) -> [Float] {
        let count = Int(GameSound.rank(top: chord).seconds * sr)
        var out = [Float](repeating: 0, count: count)
        var noise = Noise(state: 0x51A3)
        var low: Float = 0
        var phase = 0.0
        for i in 0..<count {
            let t = Double(i) / sr
            phase += 2 * .pi * (45 + 75 * exp(-t / 0.05)) / sr
            let boom = sin(phase) * exp(-t / 0.22)
            low += 0.08 * (noise.next() - low)
            let crash = Double(low) * 4 * exp(-t / 0.12)
            out[i] = Float(tanh(1.4 * (boom + crash)))
        }
        if chord {
            let shimmer = notes(sr, length: Double(count) / sr, [
                (0.02, 1046.5, 0.5), (0.02, 1318.5, 0.5), (0.02, 1568.0, 0.5), (0.02, 2093.0, 0.4),
            ])
            for i in 0..<count { out[i] += 0.5 * shimmer[i] }
        }
        return normalized(out, peak: 0.85)
    }

    /// Notes starting at given times (seconds), each a soft tone with a couple of harmonics and its own decay.
    private static func notes(_ sr: Double, length: Double, _ notes: [(start: Double, freq: Double, decay: Double)])
        -> [Float] {
        let count = Int(length * sr)
        var out = [Float](repeating: 0, count: count)
        for note in notes {
            var i = Int(note.start * sr)
            while i < count {
                let t = Double(i - Int(note.start * sr)) / sr
                let env = min(1, t / 0.003) * exp(-t / note.decay)
                if t > 0.01 && env < 0.0005 { break }
                let w = 2 * .pi * note.freq * t
                out[i] += Float((sin(w) + 0.3 * sin(2 * w) + 0.1 * sin(3 * w)) * env)
                i += 1
            }
        }
        return out
    }

    /// Plucked electric-bass-like tone.
    private static func bass(sampleRate sr: Double, semitone: Int) -> [Float] {
        let freq = 41.203 * pow(2, Double(semitone) / 12)
        let count = Int(0.7 * sr)
        var out = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(i) / sr
            let w = 2 * .pi * freq * t
            let brightness = exp(-t / 0.08)
            let v = sin(w) + 0.5 * brightness * sin(2 * w) + 0.25 * brightness * sin(3 * w)
            let env = min(1, t / 0.004) * exp(-t / 0.35)
            out[i] = Float(tanh(1.3 * v) * env)
        }
        return normalized(out, peak: 0.85)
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

import Foundation

/// Detects drum/practice-pad hits in a mono audio stream. Pure DSP, no AVFoundation.
///
/// Pipeline per sample:
/// 1. High-pass (removes rumble and handling noise), rectify, fast envelope follower.
/// 2. Background estimate that rises slowly and falls quickly, so short hits barely move it but it
///    recovers from changing room noise within a second.
/// 3. An *attack* is a rise above the threshold that is also a large jump over the lowest envelope
///    since the previous attack (the "valley"). Detection therefore never waits for silence and keeps
///    working through rolls and ringing pads.
/// 4. Attacks closer together than `clusterGap` form one cluster (flam or drag grace notes plus the
///    main stroke, buzz bounces). Each cluster yields one onset at its main (loudest, latest-on-tie)
///    attack.
struct OnsetDetector {
    struct Onset: Equatable {
        /// Index in the continuous input stream (samples since the detector started).
        var sample: Int64
        /// Envelope peak of the hit (linear, 0–1).
        var strength: Float
    }

    let sampleRate: Double
    /// 0 = only hard hits, 1 = very sensitive.
    var sensitivity: Double {
        didSet { updateThresholds() }
    }

    private(set) var processed: Int64 = 0
    /// Highest envelope value seen in the last `process` call (for level meters).
    private(set) var lastPeak: Float = 0

    // Fixed parameters.
    private let highPassCoef: Float
    private let releaseCoef: Float
    private let floorRise: Float
    private let floorFall: Float
    private let peakWindow: Int64
    private let minAttackGap: Int64
    private var clusterGap: Int64
    /// Initial period in which the background estimate settles and no hits are reported.
    private let warmup: Int64
    private let riseRatio: Float = 2.5

    // Sensitivity-dependent.
    private var floorRatio: Float = 4
    private var absoluteMin: Float = 0.01

    // Signal state.
    private var hpInput: Float = 0
    private var hpOutput: Float = 0
    private var envelope: Float = 0
    private var background: Float = 0.001
    private var valley: Float = 0

    // Attack being measured (its peak is taken over `peakWindow`).
    private var measuring = false
    private var attackStart: Int64 = 0
    private var attackPeak: Float = 0
    private var lastAttack: Int64 = .min / 2

    // Open cluster.
    private var clusterOpen = false
    private var clusterBest = Onset(sample: 0, strength: 0)
    private var clusterLastAttack: Int64 = 0

    init(sampleRate: Double, sensitivity: Double = 0.6) {
        self.sampleRate = sampleRate
        self.sensitivity = sensitivity
        let dt = 1 / sampleRate
        highPassCoef = Float(exp(-2 * .pi * 150 * dt))     // ~150 Hz high-pass
        releaseCoef = Float(exp(-dt / 0.006))              // 6 ms envelope release
        floorRise = Float(1 - exp(-dt / 1.0))              // background rises over ~1 s
        floorFall = Float(1 - exp(-dt / 0.05))             // and falls within ~50 ms
        peakWindow = Int64(0.004 * sampleRate)
        minAttackGap = Int64(0.012 * sampleRate)
        // Covers drag grace notes (≈ 30 ms apart) but separates 32nds down to ~40 ms (≈ 190 BPM).
        clusterGap = Int64(0.036 * sampleRate)
        warmup = Int64(0.3 * sampleRate)
        updateThresholds()
    }

    private mutating func updateThresholds() {
        let s = Float(min(1, max(0, sensitivity)))
        floorRatio = 6 - 4 * s                       // threshold over the background: 6× … 2×
        absoluteMin = 0.06 * (1 - s) * (1 - s) + 0.004
    }

    /// Feeds samples and returns the hits that were finalized during this call.
    mutating func process(_ samples: UnsafeBufferPointer<Float>) -> [Onset] {
        var onsets: [Onset] = []
        var peak: Float = 0
        for x in samples {
            let index = processed
            processed += 1

            let hp = highPassCoef * (hpOutput + x - hpInput)
            hpInput = x
            hpOutput = hp
            let level = abs(hp)
            envelope = level > envelope ? level : envelope * releaseCoef
            peak = max(peak, envelope)

            let warming = index < warmup
            let rising = envelope > background && !warming
            background += (envelope - background) * (rising ? floorRise : floorFall)
            background = max(background, 0.0002)
            let threshold = max(absoluteMin, background * floorRatio)
            if warming {
                valley = envelope
                continue
            }

            if measuring {
                attackPeak = max(attackPeak, envelope)
                if index - attackStart >= peakWindow {
                    measuring = false
                    addAttack(Onset(sample: attackStart, strength: attackPeak))
                    valley = envelope
                }
            } else {
                valley = min(valley, envelope)
                if envelope > threshold && envelope > valley * riseRatio && index - lastAttack >= minAttackGap {
                    measuring = true
                    attackStart = index
                    attackPeak = envelope
                    lastAttack = index
                }
            }

            if clusterOpen && !measuring && index - clusterLastAttack > clusterGap {
                onsets.append(clusterBest)
                clusterOpen = false
            }
        }
        lastPeak = peak
        return onsets
    }

    /// Attacks closer than this merge into one hit. Shorter values separate fast notes; it should
    /// stay below the shortest expected note spacing (callers derive it from tempo and pattern).
    var clusterGapSeconds: Double {
        get { Double(clusterGap) / sampleRate }
        set { clusterGap = Int64(min(0.036, max(0.010, newValue)) * sampleRate) }
    }

    mutating func process(_ samples: [Float]) -> [Onset] {
        samples.withUnsafeBufferPointer { process($0) }
    }

    private mutating func addAttack(_ attack: Onset) {
        if clusterOpen {
            // Grace notes come first and are softer; the main stroke wins, also on a near tie.
            if attack.strength >= clusterBest.strength * 0.85 {
                clusterBest = attack
            }
        } else {
            clusterOpen = true
            clusterBest = attack
        }
        clusterLastAttack = attack.sample
    }
}

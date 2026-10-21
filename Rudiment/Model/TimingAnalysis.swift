import Foundation
import RudimentAudio

/// Summary of how a challenge was played: where hits landed relative to the beat, per hand and
/// per position in the pattern.
struct TimingAnalysis: Equatable {
    struct HandStats: Equatable {
        var meanMs: Double
        var spreadMs: Double
        var count: Int
    }

    struct HistogramBin: Equatable, Identifiable {
        var lowerMs: Double
        var count: Int
        var id: Double { lowerMs }
    }

    static let binWidthMs = 10.0
    static let rangeMs = 130.0

    /// Mean offset of all hits (negative = early).
    var meanMs: Double = 0
    /// Standard deviation of offsets: lower means steadier time.
    var spreadMs: Double = 0
    var early = 0
    var onTime = 0
    var late = 0
    var hands: [Hand: HandStats] = [:]
    var histogram: [HistogramBin] = []
    /// Pattern stroke index with the lowest score, when it stands out.
    var weakestStroke: Int?

    init() {}

    init(taps: [ScoreKeeper.TapRecord], strokeCount: Int, onTimeWindowMs: Double = 35) {
        let hits = taps.compactMap(\.offsetMs)
        guard !hits.isEmpty else { return }
        meanMs = hits.reduce(0, +) / Double(hits.count)
        spreadMs = Self.standardDeviation(hits, mean: meanMs)
        early = hits.filter { $0 < -onTimeWindowMs }.count
        late = hits.filter { $0 > onTimeWindowMs }.count
        onTime = hits.count - early - late

        for hand in [Hand.right, .left] {
            let offsets = taps.filter { $0.hand == hand }.compactMap(\.offsetMs)
            guard !offsets.isEmpty else { continue }
            let mean = offsets.reduce(0, +) / Double(offsets.count)
            hands[hand] = HandStats(meanMs: mean, spreadMs: Self.standardDeviation(offsets, mean: mean), count: offsets.count)
        }

        let bins = Int(Self.rangeMs * 2 / Self.binWidthMs)
        var counts = [Int](repeating: 0, count: bins)
        for offset in hits {
            let index = Int(((offset + Self.rangeMs) / Self.binWidthMs).rounded(.down))
            counts[min(bins - 1, max(0, index))] += 1
        }
        histogram = counts.enumerated().map {
            HistogramBin(lowerMs: -Self.rangeMs + Double($0.offset) * Self.binWidthMs, count: $0.element)
        }

        // Average points per stroke position; report the weakest one if clearly below the rest.
        guard strokeCount > 1 else { return }
        var sums = [Double](repeating: 0, count: strokeCount)
        var totals = [Int](repeating: 0, count: strokeCount)
        for tap in taps where tap.strokeIndex < strokeCount {
            sums[tap.strokeIndex] += tap.points
            totals[tap.strokeIndex] += 1
        }
        let averages = sums.indices.compactMap { totals[$0] > 0 ? (index: $0, value: sums[$0] / Double(totals[$0])) : nil }
        guard averages.count > 1, let worst = averages.min(by: { $0.value < $1.value }) else { return }
        let others = averages.filter { $0.index != worst.index }.map(\.value)
        let othersMean = others.reduce(0, +) / Double(others.count)
        if othersMean - worst.value >= 0.15 { weakestStroke = worst.index }
    }

    private static func standardDeviation(_ values: [Double], mean: Double) -> Double {
        guard values.count > 1 else { return 0 }
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count - 1)
        return variance.squareRoot()
    }
}

/// One finished challenge, kept per rudiment to chart progress.
struct ChallengeRecord: Codable, Equatable, Identifiable {
    var date: Date
    var bpm: Int
    var accuracy: Double
    var stars: Int
    var meanMs: Double
    var spreadMs: Double
    var microphone: Bool
    var id: Date { date }
}

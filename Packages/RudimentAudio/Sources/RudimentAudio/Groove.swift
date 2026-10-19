import Foundation

public enum GrooveStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case off, rock, funk, shuffle, hiphop, march

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: String(localized: "없음")
        case .rock: String(localized: "록")
        case .funk: String(localized: "펑크")
        case .shuffle: String(localized: "셔플")
        case .hiphop: String(localized: "힙합")
        case .march: String(localized: "마칭")
        }
    }

    var groove: Groove? { Groove.all[self] }
}

/// A one-bar backing pattern (kick, hats, clap, bass) plus a four-bar bass progression.
///
/// Each lane is a step string covering `beats * stepsPerBeat` steps: `X` loud hit, `x` soft hit, `.` rest.
/// Bass steps use `r` (root), `5` (fifth), `o` (octave). Progression values are semitones above E1.
struct Groove: Sendable {
    enum Lane: Sendable {
        case kick, hatClosed, hatOpen, clap, bass
    }

    struct Hit: Sendable {
        var tick: Double
        var lane: Lane
        var gain: Float
        var bassInterval = 0
    }

    let beats: Int
    let stepsPerBeat: Int
    /// Delays every off-beat 16th by this fraction of a step (16th grids only).
    let swing: Double
    let progression: [Int]
    let hits: [Hit]

    init(stepsPerBeat: Int, swing: Double = 0, progression: [Int], kick: String = "", hatClosed: String = "",
         hatOpen: String = "", clap: String = "", bass: String = "", beats: Int = 4) {
        self.beats = beats
        self.stepsPerBeat = stepsPerBeat
        self.swing = swing
        self.progression = progression
        let steps = beats * stepsPerBeat
        let stepTicks = Double(Timing.ticksPerBeat) / Double(stepsPerBeat)
        var hits: [Hit] = []
        func tick(_ step: Int) -> Double {
            var t = Double(step) * stepTicks
            if stepsPerBeat == 4, step % 2 == 1 { t += swing * stepTicks }
            return t
        }
        for (lane, pattern) in [(Lane.kick, kick), (.hatClosed, hatClosed), (.hatOpen, hatOpen), (.clap, clap)] {
            guard !pattern.isEmpty else { continue }
            precondition(pattern.count == steps, "groove lane length \(pattern.count) ≠ \(steps)")
            for (step, c) in pattern.enumerated() where c != "." {
                hits.append(Hit(tick: tick(step), lane: lane, gain: c == "X" ? 1 : 0.6))
            }
        }
        if !bass.isEmpty {
            precondition(bass.count == steps, "bass lane length \(bass.count) ≠ \(steps)")
            for (step, c) in bass.enumerated() where c != "." {
                let interval = c == "5" ? 7 : c == "o" ? 12 : 0
                hits.append(Hit(tick: tick(step), lane: .bass, gain: 0.9, bassInterval: interval))
            }
        }
        self.hits = hits.sorted { $0.tick < $1.tick }
    }

    /// Highest bass semitone used, so the sound bank can pre-render enough notes.
    static let bassRange = 0...24

    static let all: [GrooveStyle: Groove] = [
        .rock: Groove(
            stepsPerBeat: 4, progression: [5, 2, 10, 0],
            kick:      "X.......X.x.....",
            hatClosed: "X.x.x.x.X.x.x.x.",
            clap:      "....X.......X...",
            bass:      "r.......r.r....."),
        .funk: Groove(
            stepsPerBeat: 4, progression: [0, 0, 0, 5],
            kick:      "X..x..x...X..x..",
            hatClosed: "XxxxXxxxXxxxXx.x",
            hatOpen:   "..............x.",
            clap:      "....X.......X...",
            bass:      "r..o..r...5.r.o."),
        .shuffle: Groove(
            stepsPerBeat: 3, progression: [5, 10, 5, 0],
            kick:      "X.....X.....",
            hatClosed: "X.xX.xX.xX.x",
            clap:      "...X.....X..",
            bass:      "r.ro.o5.5o.o"),
        .hiphop: Groove(
            stepsPerBeat: 4, swing: 0.3, progression: [2, 10, 5, 0],
            kick:      "X.....x...X..x..",
            hatClosed: "XxXxXxXxXxXxXxXx",
            clap:      "....X.......X...",
            bass:      "r.....r...o....."),
        .march: Groove(
            stepsPerBeat: 4, progression: [0],
            kick:      "X...x...X...x...",
            hatOpen:   "X.......X......."),
    ]
}

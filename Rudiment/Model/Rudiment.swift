import Foundation

/// All timing inside a pattern is expressed in ticks; one beat (quarter note) = 24 ticks.
/// 24 divides evenly into 8ths (12), 8th triplets (8), 16ths (6), 16th triplets (4) and 32nds (3).
enum Timing {
    static let ticksPerBeat = 24
}

enum Hand: String, Codable, Hashable, Sendable {
    case right = "R"
    case left = "L"

    var flipped: Hand { self == .right ? .left : .right }
}

enum Ornament: String, Codable, Hashable, Sendable, CaseIterable {
    case none
    case flam   // one grace note from the opposite hand
    case drag   // two grace notes (diddle) from the opposite hand
    case buzz   // multiple-bounce stroke
}

struct Stroke: Codable, Hashable, Sendable {
    var tick: Int
    var hand: Hand
    var accent: Bool = false
    var ornament: Ornament = .none

    func flipped(_ flip: Bool) -> Stroke {
        guard flip else { return self }
        var copy = self
        copy.hand = hand.flipped
        return copy
    }
}

enum RudimentCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case rolls, diddles, flams, drags, warmups, custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rolls: "롤 (Roll)"
        case .diddles: "디들 (Diddle)"
        case .flams: "플램 (Flam)"
        case .drags: "드래그 (Drag)"
        case .warmups: "워밍업 · 악센트"
        case .custom: "내 루디먼트"
        }
    }

    var symbol: String {
        switch self {
        case .rolls: "waveform"
        case .diddles: "repeat"
        case .flams: "music.note"
        case .drags: "music.quarternote.3"
        case .warmups: "flame"
        case .custom: "square.and.pencil"
        }
    }
}

struct Rudiment: Identifiable, Hashable, Codable, Sendable {
    var id: String
    var number: Int?
    var name: String
    var category: RudimentCategory
    /// Length of one repetition (cycle), in beats.
    var beats: Int
    var strokes: [Stroke]
    var defaultTempo: Int = 80
    /// Grid resolution (notes per beat) used by the editor; only set for user rudiments.
    var subdivision: Int?

    var totalTicks: Int { beats * Timing.ticksPerBeat }

    var displayName: String {
        if let number { return "\(number). \(name)" }
        return name
    }

    /// Sticking text such as "R L R R  L R L L", grouped by beat.
    var stickingText: String {
        var groups: [[String]] = Array(repeating: [], count: beats)
        for stroke in strokes {
            let beat = min(stroke.tick / Timing.ticksPerBeat, beats - 1)
            var token = stroke.hand.rawValue
            switch stroke.ornament {
            case .flam: token = stroke.hand.flipped.rawValue.lowercased() + token
            case .drag: token = String(repeating: stroke.hand.flipped.rawValue.lowercased(), count: 2) + token
            case .buzz: token += "z"
            case .none: break
            }
            if stroke.accent { token = ">" + token }
            groups[beat].append(token)
        }
        return groups.map { $0.joined(separator: " ") }.joined(separator: "  ")
    }
}

/// Parses the compact pattern notation used by the built-in library.
///
/// Tokens are separated by spaces. Each token is `[f|d]? (R|L|.) [>]? [z]? [*n]?`
/// - `f` flam, `d` drag prefix; `.` is a rest
/// - `>` accent, `z` buzz
/// - `*n` makes the note last n units (default 1)
enum PatternParser {
    struct ParseError: Error, CustomStringConvertible {
        let description: String
    }

    static func parse(_ text: String, unit: Int) throws -> (strokes: [Stroke], ticks: Int) {
        var strokes: [Stroke] = []
        var tick = 0
        for raw in text.split(whereSeparator: { $0 == " " || $0 == "|" }) {
            var token = Substring(raw)
            var length = 1
            if let star = token.firstIndex(of: "*") {
                guard let n = Int(token[token.index(after: star)...]), n > 0 else {
                    throw ParseError(description: "잘못된 길이: \(raw)")
                }
                length = n
                token = token[..<star]
            }
            var ornament = Ornament.none
            if token.first == "f" { ornament = .flam; token = token.dropFirst() }
            else if token.first == "d" { ornament = .drag; token = token.dropFirst() }

            guard let head = token.first else { throw ParseError(description: "빈 토큰: \(raw)") }
            token = token.dropFirst()
            let hand: Hand?
            switch head {
            case "R": hand = .right
            case "L": hand = .left
            case ".": hand = nil
            default: throw ParseError(description: "알 수 없는 손: \(raw)")
            }
            var accent = false
            for c in token {
                switch c {
                case ">": accent = true
                case "z": ornament = .buzz
                default: throw ParseError(description: "알 수 없는 기호: \(raw)")
                }
            }
            if let hand {
                strokes.append(Stroke(tick: tick, hand: hand, accent: accent, ornament: ornament))
            }
            tick += length * unit
        }
        return (strokes, tick)
    }
}

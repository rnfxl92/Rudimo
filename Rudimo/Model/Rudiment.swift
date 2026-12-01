import Foundation
import RudimoAudio

enum RudimentCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case rolls, diddles, flams, drags, warmups, custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rolls: String(localized: "롤 (Roll)")
        case .diddles: String(localized: "디들 (Diddle)")
        case .flams: String(localized: "플램 (Flam)")
        case .drags: String(localized: "드래그 (Drag)")
        case .warmups: String(localized: "워밍업 · 악센트")
        case .custom: String(localized: "내 루디먼트")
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
    var stickingText: String { stickingText(flipped: false) }

    /// The sticking as played with the lead switched: what a screen showing the flipped hands reads out.
    func stickingText(flipped: Bool) -> String {
        var groups: [[String]] = Array(repeating: [], count: beats)
        for stroke in strokes {
            let beat = min(stroke.tick / Timing.ticksPerBeat, beats - 1)
            groups[beat].append(Self.stickingToken(stroke.flipped(flipped)))
        }
        return groups.map { $0.joined(separator: " ") }.joined(separator: "  ")
    }

    /// One stroke as sticking text: ">R" for an accent, "lR" / "llR" for a flam / drag, "Rz" for a buzz.
    static func stickingToken(_ stroke: Stroke) -> String {
        var token = stroke.hand.rawValue
        switch stroke.ornament {
        case .flam: token = stroke.hand.flipped.rawValue.lowercased() + token
        case .drag: token = String(repeating: stroke.hand.flipped.rawValue.lowercased(), count: 2) + token
        case .buzz: token += "z"
        case .none: break
        }
        return stroke.accent ? ">" + token : token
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

extension SequencerPattern {
    init(_ rudiment: Rudiment) {
        self.init(rudimentID: rudiment.id, beats: rudiment.beats, strokes: rudiment.strokes)
    }
}

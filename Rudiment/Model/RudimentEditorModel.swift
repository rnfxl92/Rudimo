import Foundation
import RudimentAudio

struct EditorCell: Hashable {
    var hand: Hand?
    var accent = false
    var ornament: Ornament = .none
}

enum EditorTool: String, CaseIterable, Identifiable {
    case right, left, rest, accent, flam, drag, buzz

    var id: String { rawValue }

    var title: String {
        switch self {
        case .right: "R"
        case .left: "L"
        case .rest: String(localized: "쉼표")
        case .accent: ">"
        case .flam: String(localized: "플램")
        case .drag: String(localized: "드래그")
        case .buzz: String(localized: "버즈")
        }
    }
}

struct RudimentEditorModel: Equatable {
    static let subdivisions: [(value: Int, title: String)] = [
        (2, String(localized: "8분")), (3, String(localized: "셋잇단")), (4, String(localized: "16분")), (6, String(localized: "6잇단")), (8, String(localized: "32분")),
    ]

    var id: String
    var name: String
    var beats: Int
    var subdivision: Int
    var defaultTempo: Int
    var cells: [EditorCell]

    init(rudiment: Rudiment?) {
        if let rudiment {
            id = rudiment.id
            name = rudiment.name
            beats = rudiment.beats
            defaultTempo = rudiment.defaultTempo
            subdivision = rudiment.subdivision ?? Self.bestSubdivision(for: rudiment.strokes)
            cells = Array(repeating: EditorCell(), count: rudiment.beats * subdivision)
            let step = Timing.ticksPerBeat / subdivision
            for stroke in rudiment.strokes where stroke.tick % step == 0 {
                let index = stroke.tick / step
                if cells.indices.contains(index) {
                    cells[index] = EditorCell(hand: stroke.hand, accent: stroke.accent, ornament: stroke.ornament)
                }
            }
        } else {
            id = "custom.\(UUID().uuidString)"
            name = ""
            beats = 2
            subdivision = 4
            defaultTempo = 80
            cells = Array(repeating: EditorCell(), count: 8)
        }
    }

    /// Smallest grid that can represent every stroke position.
    static func bestSubdivision(for strokes: [Stroke]) -> Int {
        for candidate in [1, 2, 3, 4, 6, 8, 12, 24] {
            let step = Timing.ticksPerBeat / candidate
            if strokes.allSatisfy({ $0.tick % step == 0 }) { return candidate }
        }
        return 24
    }

    var hasNotes: Bool { cells.contains { $0.hand != nil } }

    /// Changes the grid, keeping every note that still lands on a grid position.
    mutating func resize(beats newBeats: Int, subdivision newSubdivision: Int) {
        let oldStep = Timing.ticksPerBeat / subdivision
        let newStep = Timing.ticksPerBeat / newSubdivision
        var newCells = Array(repeating: EditorCell(), count: newBeats * newSubdivision)
        for (index, cell) in cells.enumerated() where cell.hand != nil {
            let tick = index * oldStep
            if tick % newStep == 0, newCells.indices.contains(tick / newStep) {
                newCells[tick / newStep] = cell
            }
        }
        beats = newBeats
        subdivision = newSubdivision
        cells = newCells
    }

    mutating func apply(_ tool: EditorTool, at index: Int) {
        guard cells.indices.contains(index) else { return }
        var cell = cells[index]
        switch tool {
        case .right, .left:
            let hand: Hand = tool == .right ? .right : .left
            if cell.hand == hand {
                cell = EditorCell()
            } else {
                cell.hand = hand
            }
        case .rest:
            cell = EditorCell()
        case .accent:
            guard cell.hand != nil else { return }
            cell.accent.toggle()
        case .flam, .drag, .buzz:
            guard cell.hand != nil else { return }
            let ornament: Ornament = tool == .flam ? .flam : tool == .drag ? .drag : .buzz
            cell.ornament = cell.ornament == ornament ? .none : ornament
        }
        cells[index] = cell
    }

    mutating func fillAlternating() {
        for index in cells.indices {
            cells[index] = EditorCell(hand: index.isMultiple(of: 2) ? .right : .left)
        }
    }

    mutating func mirrorFirstHalf() {
        let half = cells.count / 2
        guard half > 0 else { return }
        for index in 0..<half {
            var cell = cells[index]
            cell.hand = cell.hand?.flipped
            cells[half + index] = cell
        }
    }

    mutating func clear() {
        cells = Array(repeating: EditorCell(), count: cells.count)
    }

    func makeRudiment() -> Rudiment {
        let step = Timing.ticksPerBeat / subdivision
        let strokes = cells.enumerated().compactMap { index, cell -> Stroke? in
            guard let hand = cell.hand else { return nil }
            return Stroke(tick: index * step, hand: hand, accent: cell.accent, ornament: cell.ornament)
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return Rudiment(id: id, number: nil, name: trimmed.isEmpty ? String(localized: "내 루디먼트") : trimmed,
                        category: .custom, beats: beats, strokes: strokes,
                        defaultTempo: defaultTempo, subdivision: subdivision)
    }
}

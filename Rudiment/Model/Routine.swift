import Foundation
import RudimentAudio

struct RoutineStep: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var rudimentID: String
    /// Number of repetitions (cycles) of the rudiment.
    var cycles: Int
    var bpm: Int
}

/// An ordered practice set: several rudiments, each for a number of cycles at a tempo.
struct Routine: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var detail: String = ""
    var steps: [RoutineStep]

    var isBuiltIn: Bool { id.hasPrefix("builtin.") }

    /// Key used for list selection, distinct from rudiment IDs.
    var selectionKey: String { Self.selectionPrefix + id }

    static let selectionPrefix = "routine:"

    /// Steps whose rudiment no longer exists (e.g. a deleted custom rudiment).
    func missingSteps(using lookup: (String) -> Rudiment?) -> [Int] {
        steps.indices.filter { lookup(steps[$0].rudimentID) == nil }
    }

    /// Approximate duration in seconds at the given tempo scale.
    func duration(using lookup: (String) -> Rudiment?, tempoPercent: Int = 100) -> Double {
        steps.reduce(0) { total, step in
            guard let rudiment = lookup(step.rudimentID) else { return total }
            let bpm = max(20, Double(step.bpm) * Double(tempoPercent) / 100)
            return total + Double(rudiment.beats * step.cycles) * 60 / bpm
        }
    }
}

enum RoutineLibrary {
    private static func step(_ number: Int, _ cycles: Int, _ bpm: Int) -> RoutineStep {
        RoutineStep(rudimentID: RudimentLibrary.id(number: number), cycles: cycles, bpm: bpm)
    }

    private static func warmup(_ name: String, _ cycles: Int, _ bpm: Int) -> RoutineStep {
        RoutineStep(rudimentID: RudimentLibrary.id(name: name), cycles: cycles, bpm: bpm)
    }

    static let all: [Routine] = [
        Routine(id: "builtin.daily-warmup", name: String(localized: "기본 워밍업"), detail: String(localized: "싱글 · 더블 · 패러디들 · 플램 · 드래그를 고르게"),
                steps: [warmup("Fours (4 per hand)", 8, 80), step(1, 8, 80), step(6, 8, 80), step(16, 8, 80),
                        step(22, 8, 70), step(31, 8, 70), step(1, 8, 100), step(16, 8, 100)]),
        Routine(id: "builtin.roll-builder", name: String(localized: "롤 빌더"), detail: String(localized: "싱글에서 시작해 홀수 스트로크 롤까지"),
                steps: [step(1, 8, 80), step(6, 8, 80), step(7, 8, 70), step(9, 4, 70), step(10, 4, 70),
                        step(13, 4, 70), step(1, 8, 110), step(6, 8, 100)]),
        Routine(id: "builtin.flam-focus", name: String(localized: "플램 집중"), detail: String(localized: "그레이스 노트 높이와 간격 다듬기"),
                steps: [step(20, 8, 70), step(21, 8, 70), step(22, 8, 80), step(24, 8, 80), step(28, 8, 80),
                        step(27, 8, 70)]),
        Routine(id: "builtin.drag-focus", name: String(localized: "드래그 집중"), detail: String(localized: "깨끗한 더블 그레이스"),
                steps: [step(31, 8, 70), step(32, 8, 70), step(34, 8, 80), step(38, 8, 70), step(39, 4, 70)]),
        Routine(id: "builtin.paradiddle-train", name: String(localized: "패러디들 트레인"), detail: String(localized: "스티킹 전환과 악센트 컨트롤"),
                steps: [step(16, 8, 90), step(17, 8, 80), step(18, 4, 90), step(19, 8, 80),
                        warmup("Paradiddle Inversions", 4, 80)]),
        Routine(id: "builtin.accent-control", name: String(localized: "악센트 컨트롤"), detail: String(localized: "16분음표 위치별 악센트"),
                steps: [warmup("Accent on 1 (16ths)", 8, 90), warmup("Accent on e (16ths)", 8, 90),
                        warmup("Accent on & (16ths)", 8, 90), warmup("Accent on a (16ths)", 8, 90),
                        warmup("Triplet Accents", 8, 90)]),
    ]
}

extension RudimentLibrary {
    static func id(number: Int) -> String {
        guard let rudiment = all.first(where: { $0.number == number }) else {
            fatalError("No PAS rudiment #\(number)")
        }
        return rudiment.id
    }

    static func id(name: String) -> String {
        guard let rudiment = all.first(where: { $0.name == name }) else {
            fatalError("No rudiment named \(name)")
        }
        return rudiment.id
    }
}

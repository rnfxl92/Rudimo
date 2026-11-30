import Foundation
import RudimoAudio

enum FirstCountTutorial {
    enum PadStep {
        case left, right, ready

        mutating func press(_ hand: Hand) {
            switch (self, hand) {
            case (.left, .left): self = .right
            case (.right, .right): self = .ready
            default: break
            }
        }

        var instruction: String {
            switch self {
            case .left: String(localized: "민트색 네모는 왼손이에요. L 패드를 눌러 보세요.")
            case .right: String(localized: "주황색 원은 오른손이에요. R 패드를 눌러 보세요.")
            case .ready: String(localized: "노트가 흰 선에 닿을 때 같은 손으로 쳐요.")
            }
        }
    }

    enum Lesson: Int, CaseIterable {
        case alternating = 1, doubles = 6, paradiddle = 16

        var title: String {
            switch self {
            case .alternating: String(localized: "번갈아 치기")
            case .doubles: String(localized: "두 번씩 치기")
            case .paradiddle: String(localized: "싱글 파라디들")
            }
        }
    }

    enum Cue: Equatable {
        case countIn, listen, play(Lesson), rest, ending

        var instruction: String {
            switch self {
            case .countIn: String(localized: "네 박을 들어요.")
            case .listen: String(localized: "먼저 드럼 박자를 들어요.")
            case .play(.alternating): String(localized: "오른손과 왼손을 번갈아 쳐요.")
            case .play(.doubles): String(localized: "오른손 두 번, 왼손 두 번씩 쳐요.")
            case .play(.paradiddle): String(localized: "R L R R, L R L L 순서로 쳐요.")
            case .rest: String(localized: "잠시 쉬고 다음 노트를 기다려요.")
            case .ending: String(localized: "마지막 소리가 멎을 때까지 들어요.")
            }
        }
    }

    /// Preview the next sticking one beat ahead, using the same notes as the judgment clock.
    static func cue(at seconds: TimeInterval, nextNote: Int, in chart: SongChart) -> Cue {
        if seconds < chart.firstBeat { return .countIn }
        let notes = chart.notes
        let preview = (seconds + chart.initialBeatDuration) * 1000
        if preview < Double(notes[0].millisecond) { return .listen }
        if chart.restMilliseconds.contains(where: { seconds * 1000 >= Double($0.lowerBound) && preview < Double($0.upperBound) }) {
            return .rest
        }
        if nextNote >= notes.count, seconds * 1000 > Double(notes[notes.count - 1].millisecond) + 350 {
            return .ending
        }
        var index = min(nextNote, notes.count - 1)
        if index > 0, Double(notes[index].millisecond) > preview { index -= 1 }
        guard let number = notes[index].rudiment.number, let lesson = Lesson(rawValue: number) else { return .listen }
        return .play(lesson)
    }

    struct LessonResult: Identifiable {
        let lesson: Lesson
        var correct = 0
        var total = 0
        var id: Lesson { lesson }
    }

    static func results(chart: SongChart, score: ScoreKeeper) -> [LessonResult] {
        let correct = Set(score.taps.lazy.filter { $0.points >= Grade.ok.points }.map(\.strokeIndex))
        var results = Lesson.allCases.map { LessonResult(lesson: $0) }
        for (index, note) in chart.notes.enumerated() {
            guard let row = results.firstIndex(where: { $0.lesson.rawValue == note.rudiment.number }) else { continue }
            results[row].total += 1
            if correct.contains(index) { results[row].correct += 1 }
        }
        return results
    }
}

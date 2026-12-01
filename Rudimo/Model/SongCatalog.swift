import Foundation

struct StageSong: Identifiable, Sendable {
    enum Difficulty: Sendable {
        case beginner, intermediate, advanced

        var title: String {
            switch self {
            case .beginner: String(localized: "초급")
            case .intermediate: String(localized: "중급")
            case .advanced: String(localized: "상급")
            }
        }
    }

    let id: String
    let title: String
    let difficulty: Difficulty
    let first: SongTake
    let second: SongTake

    var takes: [SongTake] { [first, second] }

    private init(_ id: String, _ title: String, _ firstDuration: TimeInterval, _ secondDuration: TimeInterval,
                 difficulty: Difficulty, lettered: Bool = false) {
        self.id = id
        self.title = title
        self.difficulty = difficulty
        first = SongTake(id: "\(id)-1", title: title, number: 1,
                         label: lettered ? "Take A" : "Take 01", duration: firstDuration)
        second = SongTake(id: "\(id)-2", title: title, number: 2,
                          label: lettered ? "Take B" : "Take 02", duration: secondDuration)
    }

    static let snareParadiddle = StageSong("snare-paradiddle", "Snare Paradiddle", 196.760, 214.800, difficulty: .intermediate)
    static let backbeatSteps = StageSong("backbeat-steps", "Backbeat Steps", 118.800, 118.800, difficulty: .beginner)

    static let all: [StageSong] = [
        snareParadiddle,
        backbeatSteps,
        StageSong("pocket-diddle", "Pocket Diddle", 62.600, 62.600, difficulty: .intermediate, lettered: true),
        StageSong("flam-parade", "Flam Parade", 59.520, 59.200, difficulty: .intermediate),
        StageSong("roll-circuit", "Roll Circuit", 60.0135, 60.000, difficulty: .advanced, lettered: true),
        StageSong("clave-diddle", "Clave Diddle", 179.880, 166.480, difficulty: .intermediate),
        StageSong("neon-shuffle", "Neon Shuffle", 120.000, 102.160, difficulty: .intermediate),
        StageSong("sevenfold-drive", "Sevenfold Drive", 180.000, 179.920, difficulty: .advanced)
    ]
}

struct SongTake: CaseIterable, Identifiable, Hashable, Sendable {
    /// Score and accuracy are independent personal bests under the same scoring rules.
    struct PersonalBest: Codable, Equatable {
        let score: Int
        let accuracy: Double
        let scoringVersion: Int

        var rank: ChallengeRank { ChallengeRank(accuracy: accuracy) }
    }

    let id: String
    let title: String
    let number: Int
    let label: String
    let duration: TimeInterval

    static let first = StageSong.snareParadiddle.first
    static let second = StageSong.snareParadiddle.second
    static let firstCount = SongTake(id: "first-count", title: "First Count", number: 1,
                                     label: String(localized: "튜토리얼"), duration: 59.960)
    static let allCases = [firstCount] + StageSong.all.flatMap(\.takes)

    func resource(_ ext: String, in bundle: Bundle = .main) throws -> URL {
        guard let url = bundle.url(forResource: id, withExtension: ext) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return url
    }
}

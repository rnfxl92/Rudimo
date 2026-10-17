import Foundation
import Observation

struct RudimentStats: Codable, Equatable {
    var lastBPM: Int?
    var bestBPM: Int?
    var practiceSeconds: Double = 0
    var favorite = false
    var lastPracticed: Date?
    // Challenge (rhythm game) records
    var bestStars: Int?
    var bestAccuracy: Double?
    var bestScore: Int?
    /// Highest BPM cleared with the ladder accuracy.
    var ladderBPM: Int?
}

struct ChallengeOutcome: Equatable {
    var bpm: Int
    var accuracy: Double
    var stars: Int
    var score: Int
    var maxCombo: Int
    var counts: [Grade: Int]
    var newBestStars = false
    var newBestScore = false
    var clearedLadder = false
}

/// User-owned data: custom rudiments, per-rudiment stats and practice time. Stored as JSON.
@MainActor
@Observable
final class UserLibrary {
    private struct Snapshot: Codable {
        var customRudiments: [Rudiment] = []
        var stats: [String: RudimentStats] = [:]
        var dailySeconds: [String: Double] = [:]
    }

    private(set) var customRudiments: [Rudiment] = []
    private(set) var stats: [String: RudimentStats] = [:]
    private(set) var dailySeconds: [String: Double] = [:]

    @ObservationIgnored private let fileURL: URL?

    init(fileURL: URL? = UserLibrary.defaultURL) {
        self.fileURL = fileURL
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return }
        do {
            let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
            customRudiments = snapshot.customRudiments
            stats = snapshot.stats
            dailySeconds = snapshot.dailySeconds
        } catch {
            // Never overwrite data we could not read: keep a copy before the next save replaces it.
            let stamp = Int(Date().timeIntervalSince1970)
            let backup = fileURL.deletingLastPathComponent()
                .appendingPathComponent("userdata.unreadable-\(stamp).json")
            try? FileManager.default.copyItem(at: fileURL, to: backup)
        }
    }

    nonisolated static var defaultURL: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("userdata.json")
    }

    var allRudiments: [Rudiment] { RudimentLibrary.all + customRudiments }

    func rudiment(id: String) -> Rudiment? {
        allRudiments.first { $0.id == id }
    }

    func stats(for id: String) -> RudimentStats { stats[id] ?? RudimentStats() }

    var totalSeconds: Double { dailySeconds.values.reduce(0, +) }

    var todaySeconds: Double { dailySeconds[Self.dayKey(Date())] ?? 0 }

    /// Number of consecutive days (ending today or yesterday) with practice.
    var streakDays: Int {
        let calendar = Calendar.current
        var day = calendar.startOfDay(for: Date())
        if (dailySeconds[Self.dayKey(day)] ?? 0) < 1 {
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        var count = 0
        while (dailySeconds[Self.dayKey(day)] ?? 0) >= 1 {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    // MARK: Mutations

    func toggleFavorite(_ id: String) {
        stats[id, default: RudimentStats()].favorite.toggle()
        save()
    }

    func record(rudimentID: String, seconds: Double, bpm: Int) {
        guard seconds > 0 else { return }
        var entry = stats[rudimentID, default: RudimentStats()]
        entry.practiceSeconds += seconds
        entry.lastBPM = bpm
        entry.bestBPM = max(entry.bestBPM ?? 0, bpm)
        entry.lastPracticed = Date()
        stats[rudimentID] = entry
        dailySeconds[Self.dayKey(Date()), default: 0] += seconds
        save()
    }

    /// Stores a finished challenge and flags which records it broke.
    func recordChallenge(rudimentID: String, outcome: inout ChallengeOutcome) {
        var entry = stats[rudimentID, default: RudimentStats()]
        if outcome.stars > (entry.bestStars ?? 0) {
            entry.bestStars = outcome.stars
            outcome.newBestStars = true
        }
        if outcome.score > (entry.bestScore ?? 0) {
            entry.bestScore = outcome.score
            outcome.newBestScore = true
        }
        entry.bestAccuracy = max(entry.bestAccuracy ?? 0, outcome.accuracy)
        if outcome.accuracy >= ScoreKeeper.ladderPassAccuracy, outcome.bpm > (entry.ladderBPM ?? 0) {
            entry.ladderBPM = outcome.bpm
            outcome.clearedLadder = true
        }
        stats[rudimentID] = entry
        save()
    }

    var totalStars: Int { stats.values.reduce(0) { $0 + ($1.bestStars ?? 0) } }

    func saveCustom(_ rudiment: Rudiment) {
        if let index = customRudiments.firstIndex(where: { $0.id == rudiment.id }) {
            customRudiments[index] = rudiment
        } else {
            customRudiments.append(rudiment)
        }
        save()
    }

    func deleteCustom(id: String) {
        customRudiments.removeAll { $0.id == id }
        stats[id] = nil
        save()
    }

    func resetPracticeTime() {
        dailySeconds = [:]
        for key in stats.keys { stats[key]?.practiceSeconds = 0 }
        save()
    }

    private func save() {
        guard let fileURL else { return }
        let snapshot = Snapshot(customRudiments: customRudiments, stats: stats, dailySeconds: dailySeconds)
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

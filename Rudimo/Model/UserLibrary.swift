import Foundation
import Observation
import RudimoAudio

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
    /// `ScoreKeeper.scoringVersion` that `bestScore` was made under (nil: the first rules).
    var scoringVersion: Int?
    /// Highest BPM cleared with the ladder accuracy.
    var ladderBPM: Int?

    /// Best score under the current scoring rules; older ones aren't comparable.
    var currentBestScore: Int? { scoringVersion == ScoreKeeper.scoringVersion ? bestScore : nil }
}

/// Letter grade of a challenge, from its accuracy.
enum ChallengeRank: String, CaseIterable {
    case s = "S", a = "A", b = "B", c = "C", d = "D"

    init(accuracy: Double) {
        switch accuracy {
        case 0.97...: self = .s
        case ScoreKeeper.ladderPassAccuracy...: self = .a
        case 0.8...: self = .b
        case 0.65...: self = .c
        default: self = .d
        }
    }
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
    var completedDaily = false
    var analysis = TimingAnalysis()
    var microphone = false
    var rudimentID: String?
    /// Total XP before this run, and what the run added (daily challenge included).
    var xpBefore = 0
    var xpEarned = 0
    /// Extra taps that counted against accuracy (and broke the combo).
    var penalizedStrays = 0

    var rank: ChallengeRank { ChallengeRank(accuracy: accuracy) }

    private var noteCount: Int { counts.values.reduce(0, +) }
    /// Every note kept the combo going, and no stray tap broke it (not even one after the last note).
    var isFullCombo: Bool { noteCount > 0 && maxCombo == noteCount && penalizedStrays == 0 }
    var isAllPerfect: Bool { isFullCombo && counts[.perfect] == noteCount }
}

/// User-owned data: custom rudiments and routines, per-rudiment stats, practice time and progress
/// (XP, badges, daily challenges). Stored as JSON.
@MainActor
@Observable
final class UserLibrary {
    private struct Snapshot: Codable {
        var customRudiments: [Rudiment] = []
        var stats: [String: RudimentStats] = [:]
        var dailySeconds: [String: Double] = [:]
        var customRoutines: [Routine] = []
        var xp: Int?
        var badges: [String: Date] = [:]
        var dailyCompleted: [String: String] = [:]
        var challengesPlayed = 0
        var micChallengesPlayed = 0
        var routinesCompleted = 0
        var challengeHistory: [String: [ChallengeRecord]] = [:]
        var songBests: [String: SongTake.PersonalBest] = [:]

        init() {}

        /// Records that could not be decoded and were skipped (the file is backed up if non-zero).
        var droppedRecords = 0

        private enum CodingKeys: String, CodingKey {
            case customRudiments, stats, dailySeconds, customRoutines, xp, badges, dailyCompleted
            case challengesPlayed, micChallengesPlayed, routinesCompleted, challengeHistory, songBests
        }

        /// Missing fields (older files) get defaults. Malformed *records* are skipped one by one and
        /// counted, so one bad entry never empties a whole collection; a malformed container throws.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func list<T: Decodable>(_ key: CodingKeys) throws -> [T] {
                let items = try c.decodeIfPresent([Lossy<T>].self, forKey: key) ?? []
                droppedRecords += items.filter { $0.value == nil }.count
                return items.compactMap(\.value)
            }
            func map<T: Decodable>(_ key: CodingKeys) throws -> [String: T] {
                let items = try c.decodeIfPresent([String: Lossy<T>].self, forKey: key) ?? [:]
                droppedRecords += items.values.filter { $0.value == nil }.count
                return items.compactMapValues(\.value)
            }
            customRudiments = try list(.customRudiments)
            customRoutines = try list(.customRoutines)
            stats = try map(.stats)
            dailySeconds = try map(.dailySeconds)
            badges = try map(.badges)
            dailyCompleted = try map(.dailyCompleted)
            xp = try c.decodeIfPresent(Int.self, forKey: .xp)
            challengesPlayed = try c.decodeIfPresent(Int.self, forKey: .challengesPlayed) ?? 0
            micChallengesPlayed = try c.decodeIfPresent(Int.self, forKey: .micChallengesPlayed) ?? 0
            routinesCompleted = try c.decodeIfPresent(Int.self, forKey: .routinesCompleted) ?? 0
            challengeHistory = try map(.challengeHistory)
            songBests = try map(.songBests)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(customRudiments, forKey: .customRudiments)
            try c.encode(customRoutines, forKey: .customRoutines)
            try c.encode(stats, forKey: .stats)
            try c.encode(dailySeconds, forKey: .dailySeconds)
            try c.encode(badges, forKey: .badges)
            try c.encode(dailyCompleted, forKey: .dailyCompleted)
            try c.encodeIfPresent(xp, forKey: .xp)
            try c.encode(challengesPlayed, forKey: .challengesPlayed)
            try c.encode(micChallengesPlayed, forKey: .micChallengesPlayed)
            try c.encode(routinesCompleted, forKey: .routinesCompleted)
            try c.encode(challengeHistory, forKey: .challengeHistory)
            try c.encode(songBests, forKey: .songBests)
        }
    }

    /// Decodes a value or nil instead of failing the surrounding collection.
    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws {
            value = try? T(from: decoder)
        }
    }

    private(set) var customRudiments: [Rudiment] = []
    private(set) var stats: [String: RudimentStats] = [:]
    private(set) var dailySeconds: [String: Double] = [:]
    private(set) var customRoutines: [Routine] = []
    private(set) var xp = 0
    private(set) var badges: [String: Date] = [:]
    /// Day key → rudiment ID of completed daily challenges.
    private(set) var dailyCompleted: [String: String] = [:]
    private(set) var challengesPlayed = 0
    private(set) var micChallengesPlayed = 0
    private(set) var routinesCompleted = 0
    /// Recent challenge results per rudiment (newest last, capped).
    private(set) var challengeHistory: [String: [ChallengeRecord]] = [:]
    private var songBests: [String: SongTake.PersonalBest] = [:]
    static let historyLimit = 50
    /// Toasts waiting to be shown, oldest first.
    private(set) var celebrations: [Celebration] = []

    @ObservationIgnored private let fileURL: URL?
    /// Set when the saved file exists but couldn't be read; nothing is written over it then.
    @ObservationIgnored private(set) var savesBlocked = false
    /// Something changed while saves were blocked, so a late load would drop it.
    @ObservationIgnored private var changedWhileBlocked = false
    /// Tells the user that this run's progress won't be kept; the UI clears it.
    var showsUnreadableDataWarning = false
    /// Writes run here, off the main thread and in order; reads go through it too, so a library
    /// never loads a file that an earlier instance is still writing.
    private static let ioQueue = DispatchQueue(label: "Rudimo.UserLibrary.io", qos: .utility)

    init(fileURL: URL? = UserLibrary.defaultURL) {
        self.fileURL = fileURL
        load()
    }

    /// Reads the saved file. A file that exists but can't be read blocks saving, so the user's data
    /// isn't replaced by this run's empty library.
    @discardableResult
    private func load() -> Bool {
        guard let fileURL else { return false }
        let read = Self.ioQueue.sync { Result { try Data(contentsOf: fileURL) } }
        let data: Data
        switch read {
        case .success(let contents):
            data = contents
        case .failure(let error) where Self.isMissingFile(error):
            savesBlocked = false
            return false   // First launch.
        case .failure:
            // Not `fileExists`: it also says false when the folder can't be read, which would look
            // like a first launch and let the next save replace the data.
            savesBlocked = true
            return false
        }
        savesBlocked = false
        do {
            let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
            if snapshot.droppedRecords > 0 { Self.backUp(fileURL) }
            customRudiments = snapshot.customRudiments
            stats = snapshot.stats
            dailySeconds = snapshot.dailySeconds
            customRoutines = snapshot.customRoutines
            badges = snapshot.badges
            dailyCompleted = snapshot.dailyCompleted
            challengesPlayed = snapshot.challengesPlayed
            micChallengesPlayed = snapshot.micChallengesPlayed
            routinesCompleted = snapshot.routinesCompleted
            challengeHistory = snapshot.challengeHistory
            songBests = snapshot.songBests
            // Data from before XP existed: credit past practice and stars once.
            xp = snapshot.xp ?? (Leveling.practiceXP(seconds: dailySeconds.values.reduce(0, +)) + totalStars * 20)
            if snapshot.xp == nil {
                for badge in BadgeCatalog.all where badge.isEarned(facts) { badges[badge.id] = Date() }
            }
        } catch {
            Self.backUp(fileURL)
        }
        return true
    }

    private static func isMissingFile(_ error: Error) -> Bool {
        if (error as? CocoaError)?.code == .fileReadNoSuchFile { return true }
        let underlying = (error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError
        return underlying?.domain == NSPOSIXErrorDomain && underlying?.code == Int(ENOENT)
    }

    /// Call when the app becomes active. A prewarmed launch can run before the first unlock, when
    /// the file is still protected; read it again now, as long as nothing has changed in memory.
    /// If it still can't be read (or changes would be lost), warn that this run won't be saved.
    /// Returns true when the saved data was loaded just now.
    @discardableResult
    func retryLoadIfBlocked() -> Bool {
        guard savesBlocked, !showsUnreadableDataWarning else { return false }
        let loaded = !changedWhileBlocked && load()
        if savesBlocked { showsUnreadableDataWarning = true }
        return loaded
    }

    /// Never overwrite data we could not fully read: keep a copy before the next save replaces it.
    private static func backUp(_ fileURL: URL) {
        let stamp = Int(Date().timeIntervalSince1970)
        let backup = fileURL.deletingLastPathComponent().appendingPathComponent("userdata.unreadable-\(stamp).json")
        try? FileManager.default.copyItem(at: fileURL, to: backup)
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

    func songBest(for take: SongTake) -> SongTake.PersonalBest? {
        guard let best = songBests[take.id], best.scoringVersion == ScoreKeeper.scoringVersion else { return nil }
        return best
    }

    func recordSong(_ take: SongTake, score: Int, accuracy: Double) {
        let previous = songBest(for: take)
        let best = SongTake.PersonalBest(score: max(score, previous?.score ?? 0),
                                        accuracy: max(accuracy, previous?.accuracy ?? 0),
                                        scoringVersion: ScoreKeeper.scoringVersion)
        guard best != previous else { return }
        songBests[take.id] = best
        save()
    }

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

    /// A tempo held for less than this (e.g. passing through while dragging) is not a best BPM.
    static let bestBPMMinimumSeconds = 2.0

    /// Adds practice time that ended at `end`. Time before midnight is credited to the previous day.
    /// `tempoHeldSeconds` is how long `bpm` had been played (it may be longer than this piece).
    func record(rudimentID: String, seconds: Double, bpm: Int, tempoHeldSeconds: Double? = nil,
                endingAt end: Date = Date()) {
        guard seconds > 0 else { return }
        if stats[rudimentID] != nil || rudiment(id: rudimentID) != nil {
            var entry = stats[rudimentID, default: RudimentStats()]
            entry.practiceSeconds += seconds
            entry.lastBPM = bpm
            if (tempoHeldSeconds ?? seconds) >= Self.bestBPMMinimumSeconds {
                entry.bestBPM = max(entry.bestBPM ?? 0, bpm)
            }
            entry.lastPracticed = end
            stats[rudimentID] = entry
        }
        for (day, part) in Self.splitByDay(seconds: seconds, endingAt: end) {
            dailySeconds[day, default: 0] += part
        }
        // Fractional XP is carried as practice time; award whole points per completed 10 s.
        let before = Leveling.practiceXP(seconds: totalSeconds - seconds)
        addXP(Leveling.practiceXP(seconds: totalSeconds) - before)
        evaluateBadges()
        save()
    }

    /// Stores a finished challenge and flags which records it broke.
    func recordChallenge(rudimentID: String, outcome: inout ChallengeOutcome, microphone: Bool = false) {
        // Today's goal is derived from the ladder; read it before this run raises the ladder.
        let today = dailyChallenge()
        outcome.xpBefore = xp
        defer { outcome.xpEarned = xp - outcome.xpBefore }
        var entry = stats[rudimentID, default: RudimentStats()]
        if outcome.stars > (entry.bestStars ?? 0) {
            entry.bestStars = outcome.stars
            outcome.newBestStars = true
        }
        if entry.scoringVersion != ScoreKeeper.scoringVersion {
            entry.bestScore = nil
            entry.scoringVersion = ScoreKeeper.scoringVersion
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
        var history = challengeHistory[rudimentID, default: []]
        history.append(ChallengeRecord(date: Date(), bpm: outcome.bpm, accuracy: outcome.accuracy, stars: outcome.stars,
                                       meanMs: outcome.analysis.meanMs, spreadMs: outcome.analysis.spreadMs,
                                       microphone: microphone))
        challengeHistory[rudimentID] = Array(history.suffix(Self.historyLimit))
        challengesPlayed += 1
        if microphone { micChallengesPlayed += 1 }
        addXP(Leveling.challengeXP(stars: outcome.stars, accuracy: outcome.accuracy, microphone: microphone))
        if dailyCompleted[today.dayKey] == nil, today.isMet(by: outcome, rudimentID: rudimentID) {
            dailyCompleted[today.dayKey] = rudimentID
            outcome.completedDaily = true
            celebrations.append(Celebration(kind: .daily))
            addXP(Leveling.dailyXP)
        }
        evaluateBadges()
        save()
    }

    func recordRoutineCompleted(_ routine: Routine) {
        routinesCompleted += 1
        celebrations.append(Celebration(kind: .routine(routine.name)))
        addXP(Leveling.routineXP)
        evaluateBadges()
        save()
    }

    // MARK: Progress

    var level: (level: Int, progress: Int, needed: Int) { Leveling.level(for: xp) }

    func dailyChallenge(for date: Date = Date()) -> DailyChallenge {
        DailyChallenge.forDay(Self.dayKey(date)) { self.stats(for: $0) }
    }

    var isTodayDailyDone: Bool { dailyCompleted[Self.dayKey(Date())] != nil }

    var facts: ProgressFacts {
        let practiced = stats.filter { $0.value.practiceSeconds > 0 }.map(\.key)
        let pasIDs = Set(RudimentLibrary.all.filter { $0.number != nil }.map(\.id))
        return ProgressFacts(
            totalSeconds: totalSeconds,
            streakDays: streakDays,
            practicedRudiments: practiced.count,
            practicedPAS: practiced.filter { pasIDs.contains($0) }.count,
            totalStars: totalStars,
            threeStarRudiments: stats.values.filter { ($0.bestStars ?? 0) >= 3 }.count,
            clearedLadderMaxBPM: stats.values.compactMap(\.ladderBPM).max() ?? 0,
            challengesPlayed: challengesPlayed,
            micChallengesPlayed: micChallengesPlayed,
            routinesCompleted: routinesCompleted,
            dailyCompleted: dailyCompleted.count,
            customRudiments: customRudiments.count,
            level: level.level)
    }

    func dismissCelebration() {
        if !celebrations.isEmpty { celebrations.removeFirst() }
    }

    /// Drops pending level-up banners; the challenge result shows the level-up itself.
    func dismissLevelCelebrations() {
        celebrations.removeAll { if case .level = $0.kind { true } else { false } }
    }

    private func addXP(_ amount: Int) {
        guard amount > 0 else { return }
        let before = level.level
        xp += amount
        let after = level.level
        if after > before { celebrations.append(Celebration(kind: .level(after))) }
    }

    private func evaluateBadges() {
        let facts = self.facts
        for badge in BadgeCatalog.all where badges[badge.id] == nil && badge.isEarned(facts) {
            badges[badge.id] = Date()
            celebrations.append(Celebration(kind: .badge(badge.id)))
        }
    }

    var totalStars: Int { stats.values.reduce(0) { $0 + ($1.bestStars ?? 0) } }

    func saveCustom(_ rudiment: Rudiment) {
        if let index = customRudiments.firstIndex(where: { $0.id == rudiment.id }) {
            customRudiments[index] = rudiment
        } else {
            customRudiments.append(rudiment)
        }
        evaluateBadges()
        save()
    }

    // MARK: Routines

    var allRoutines: [Routine] { RoutineLibrary.all + customRoutines }

    func routine(id: String) -> Routine? { allRoutines.first { $0.id == id } }

    func saveRoutine(_ routine: Routine) {
        if let index = customRoutines.firstIndex(where: { $0.id == routine.id }) {
            customRoutines[index] = routine
        } else {
            customRoutines.append(routine)
        }
        save()
    }

    func deleteRoutine(id: String) {
        customRoutines.removeAll { $0.id == id }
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

    /// Blocks until every save so far is on disk (call before the app may be suspended).
    func waitForPendingWrites() {
        Self.ioQueue.sync {}
    }

    private func save() {
        guard let fileURL else { return }
        guard !savesBlocked else {
            changedWhileBlocked = true
            return
        }
        var snapshot = Snapshot()
        snapshot.customRudiments = customRudiments
        snapshot.stats = stats
        snapshot.dailySeconds = dailySeconds
        snapshot.customRoutines = customRoutines
        snapshot.xp = xp
        snapshot.badges = badges
        snapshot.dailyCompleted = dailyCompleted
        snapshot.challengesPlayed = challengesPlayed
        snapshot.micChallengesPlayed = micChallengesPlayed
        snapshot.routinesCompleted = routinesCompleted
        snapshot.challengeHistory = challengeHistory
        snapshot.songBests = songBests
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        Self.ioQueue.async {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    /// Splits `seconds` ending at `end` into per-day amounts, walking back from midnight to midnight.
    static func splitByDay(seconds: Double, endingAt end: Date,
                           calendar: Calendar = .current) -> [(day: String, seconds: Double)] {
        var result: [(day: String, seconds: Double)] = []
        var remaining = seconds
        var dayEnd = end
        var dayStart = calendar.startOfDay(for: end)
        while remaining > 0 {
            let part = min(remaining, dayEnd.timeIntervalSince(dayStart))
            if part > 0 { result.append((dayKey(dayStart, calendar: calendar), part)) }
            remaining -= part
            dayEnd = dayStart
            // startOfDay of the previous day's last second: a day may begin at 01:00 when DST starts at midnight.
            dayStart = calendar.startOfDay(for: dayStart.addingTimeInterval(-1))
        }
        return result
    }

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

import Foundation
import RudimentAudio

/// Experience points and levels. Level n → n+1 costs 100·n XP, so early levels come quickly.
enum Leveling {
    static func xpToAdvance(from level: Int) -> Int { 100 * level }

    static func level(for xp: Int) -> (level: Int, progress: Int, needed: Int) {
        var level = 1
        var remaining = max(0, xp)
        while remaining >= xpToAdvance(from: level) {
            remaining -= xpToAdvance(from: level)
            level += 1
        }
        return (level, remaining, xpToAdvance(from: level))
    }

    // XP rewards.
    static func practiceXP(seconds: Double) -> Int { Int(seconds / 10) }
    static func challengeXP(stars: Int, accuracy: Double, microphone: Bool) -> Int {
        10 + stars * 20 + Int(accuracy * 20) + (microphone ? 10 : 0)
    }
    static let routineXP = 50
    static let dailyXP = 100
}

/// Everything badge conditions look at, computed from the user's records.
struct ProgressFacts: Equatable {
    var totalSeconds: Double = 0
    var streakDays = 0
    var practicedRudiments = 0
    var practicedPAS = 0
    var totalStars = 0
    var threeStarRudiments = 0
    var clearedLadderMaxBPM = 0
    var challengesPlayed = 0
    var micChallengesPlayed = 0
    var routinesCompleted = 0
    var dailyCompleted = 0
    var customRudiments = 0
    var level = 1
}

struct Badge: Identifiable, Sendable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    /// Progress towards the badge, 0…1.
    let progress: @Sendable (ProgressFacts) -> Double

    func isEarned(_ facts: ProgressFacts) -> Bool { progress(facts) >= 1 }
}

enum BadgeCatalog {
    private static func ratio(_ value: Double, _ goal: Double) -> Double { min(1, value / goal) }

    static let all: [Badge] = [
        Badge(id: "first-steps", title: String(localized: "첫 걸음"), detail: String(localized: "처음으로 연습하기"), symbol: "figure.walk") {
            ratio($0.totalSeconds, 1)
        },
        Badge(id: "hour", title: String(localized: "1시간"), detail: String(localized: "누적 연습 1시간"), symbol: "clock") {
            ratio($0.totalSeconds, 3600)
        },
        Badge(id: "ten-hours", title: String(localized: "10시간"), detail: String(localized: "누적 연습 10시간"), symbol: "clock.badge.checkmark") {
            ratio($0.totalSeconds, 36_000)
        },
        Badge(id: "streak-7", title: String(localized: "일주일 연속"), detail: String(localized: "7일 연속 연습"), symbol: "flame") {
            ratio(Double($0.streakDays), 7)
        },
        Badge(id: "streak-30", title: String(localized: "한 달 연속"), detail: String(localized: "30일 연속 연습"), symbol: "flame.fill") {
            ratio(Double($0.streakDays), 30)
        },
        Badge(id: "explorer", title: String(localized: "탐험가"), detail: String(localized: "루디먼트 10개 연습"), symbol: "map") {
            ratio(Double($0.practicedRudiments), 10)
        },
        Badge(id: "pas-40", title: String(localized: "PAS 40 완주"), detail: String(localized: "40개 표준 루디먼트를 모두 연습"), symbol: "rosette") {
            ratio(Double($0.practicedPAS), 40)
        },
        Badge(id: "first-challenge", title: String(localized: "도전자"), detail: String(localized: "챌린지 처음 완료"), symbol: "gamecontroller") {
            ratio(Double($0.challengesPlayed), 1)
        },
        Badge(id: "three-stars", title: String(localized: "완벽주의자"), detail: String(localized: "별 3개 받기"), symbol: "star.fill") {
            ratio(Double($0.threeStarRudiments), 1)
        },
        Badge(id: "star-collector", title: String(localized: "별 수집가"), detail: String(localized: "별 30개 모으기"), symbol: "sparkles") {
            ratio(Double($0.totalStars), 30)
        },
        Badge(id: "ladder-120", title: "120 BPM", detail: String(localized: "사다리 120 BPM 클리어"), symbol: "stairs") {
            ratio(Double($0.clearedLadderMaxBPM), 120)
        },
        Badge(id: "ladder-160", title: "160 BPM", detail: String(localized: "사다리 160 BPM 클리어"), symbol: "hare") {
            ratio(Double($0.clearedLadderMaxBPM), 160)
        },
        Badge(id: "real-pad", title: String(localized: "진짜 스틱"), detail: String(localized: "마이크 챌린지 완료"), symbol: "mic.fill") {
            ratio(Double($0.micChallengesPlayed), 1)
        },
        Badge(id: "routine", title: String(localized: "루틴 마스터"), detail: String(localized: "루틴 5번 완주"), symbol: "list.bullet.rectangle") {
            ratio(Double($0.routinesCompleted), 5)
        },
        Badge(id: "daily-7", title: String(localized: "오늘의 챌린지 7회"), detail: String(localized: "오늘의 챌린지 7번 달성"), symbol: "calendar") {
            ratio(Double($0.dailyCompleted), 7)
        },
        Badge(id: "composer", title: String(localized: "작곡가"), detail: String(localized: "나만의 루디먼트 만들기"), symbol: "square.and.pencil") {
            ratio(Double($0.customRudiments), 1)
        },
        Badge(id: "level-10", title: String(localized: "레벨 10"), detail: String(localized: "레벨 10 달성"), symbol: "crown") {
            ratio(Double($0.level), 10)
        },
    ]
}

/// One rudiment per day, the same for everyone on that date, with a tempo and star goal.
struct DailyChallenge: Equatable {
    var dayKey: String
    var rudimentID: String
    var bpm: Int
    var goalStars: Int

    /// Picks a PAS rudiment from the date. The tempo follows the user's ladder for that rudiment.
    static func forDay(_ dayKey: String, stats: (String) -> RudimentStats) -> DailyChallenge {
        let pas = RudimentLibrary.all.filter { $0.number != nil }
        // FNV-1a over the day key: stable across launches and devices.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in dayKey.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        let rudiment = pas[Int(hash % UInt64(pas.count))]
        let cleared = stats(rudiment.id).ladderBPM
        let bpm = cleared.map { $0 + 5 } ?? rudiment.defaultTempo
        return DailyChallenge(dayKey: dayKey, rudimentID: rudiment.id, bpm: min(240, bpm), goalStars: 2)
    }

    func isMet(by outcome: ChallengeOutcome, rudimentID: String) -> Bool {
        rudimentID == self.rudimentID && outcome.bpm >= bpm && outcome.stars >= goalStars
    }
}

/// Something worth a toast: a badge, a level, a finished daily challenge or routine.
struct Celebration: Identifiable, Equatable {
    enum Kind: Equatable {
        case badge(String)
        case level(Int)
        case daily
        case routine(String)
    }

    let id = UUID()
    let kind: Kind

    var title: String {
        switch kind {
        case .badge(let id): String(localized: "배지 획득: \(BadgeCatalog.all.first { $0.id == id }?.title ?? id)")
        case .level(let level): String(localized: "레벨 \(level) 달성!")
        case .daily: String(localized: "오늘의 챌린지 완료!")
        case .routine(let name): String(localized: "루틴 완주: \(name)")
        }
    }

    var symbol: String {
        switch kind {
        case .badge(let id): BadgeCatalog.all.first { $0.id == id }?.symbol ?? "rosette"
        case .level: "arrow.up.circle.fill"
        case .daily: "calendar.badge.checkmark"
        case .routine: "checkmark.seal.fill"
        }
    }
}

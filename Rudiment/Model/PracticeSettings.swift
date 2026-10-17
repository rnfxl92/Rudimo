import Foundation

enum HandMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case both, rightOnly, leftOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .both: "양손"
        case .rightOnly: "오른손만"
        case .leftOnly: "왼손만"
        }
    }

    func plays(_ hand: Hand) -> Bool {
        switch self {
        case .both: true
        case .rightOnly: hand == .right
        case .leftOnly: hand == .left
        }
    }
}

enum MetronomeSound: String, Codable, CaseIterable, Identifiable, Sendable {
    case click, woodblock, beep, hihat

    var id: String { rawValue }

    var title: String {
        switch self {
        case .click: "클릭"
        case .woodblock: "우드블록"
        case .beep: "비프"
        case .hihat: "하이햇"
        }
    }
}

enum AccelMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case toTarget, pingPong, free

    var id: String { rawValue }

    var title: String {
        switch self {
        case .toTarget: "목표까지"
        case .pingPong: "왕복"
        case .free: "자유 (계속 증가)"
        }
    }
}

struct AccelSettings: Codable, Equatable, Sendable {
    var enabled = false
    var mode: AccelMode = .toTarget
    var startBPM = 60
    var targetBPM = 120
    var stepBPM = 2
    var everyCycles = 4
}

struct RandomSettings: Codable, Equatable, Sendable {
    var enabled = false
    var categories: Set<RudimentCategory> = [.rolls, .diddles, .flams, .drags]
    var everyCycles = 8
}

struct PracticeSettings: Codable, Equatable, Sendable {
    // Sound
    var drumSoundOn = true
    var drumVolume = 0.9
    var metronomeOn = true
    var metronomeSound: MetronomeSound = .click
    var metronomeVolume = 0.8
    var accentFirstBeat = true
    var subdivisionClicks = false

    // Practice
    var handMode: HandMode = .both
    var countInBeats = 4
    var autoFlipEvery = 0
    var accel = AccelSettings()
    var random = RandomSettings()

    // Display / session
    var visualBlink = true
    var keepScreenOn = true
    var postureReminderMinutes = 0
    var postureReminderSound = true

    static let storageKey = "practiceSettings.v1"

    static func load(from defaults: UserDefaults = .standard) -> PracticeSettings {
        guard let data = defaults.data(forKey: storageKey),
              let settings = try? JSONDecoder().decode(PracticeSettings.self, from: data) else {
            return PracticeSettings()
        }
        return settings
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}

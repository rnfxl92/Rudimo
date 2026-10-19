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

enum ChallengeInput: String, Codable, CaseIterable, Identifiable, Sendable {
    case touch, microphone

    var id: String { rawValue }

    var title: String {
        switch self {
        case .touch: "화면 패드"
        case .microphone: "마이크"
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

    // Backing track
    var groove: GrooveStyle = .off
    var backingVolume = 0.7

    // Game
    /// Added to every tap time; positive values compensate for taps registering late.
    var inputOffsetMs = 0.0
    var challengeInput: ChallengeInput = .touch
    var micSensitivity = 0.6
    var micEchoCancellation = true
    /// Like `inputOffsetMs`, for microphone input (its latency differs from touch).
    var micOffsetMs = 0.0

    /// Offset for the active challenge input.
    var activeInputOffsetMs: Double {
        challengeInput == .microphone ? micOffsetMs : inputOffsetMs
    }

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

extension AccelSettings {
    private enum CodingKeys: String, CodingKey {
        case enabled, mode, startBPM, targetBPM, stepBPM, everyCycles
    }

    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? enabled
        mode = (try? c.decodeIfPresent(AccelMode.self, forKey: .mode)) ?? mode
        startBPM = (try? c.decodeIfPresent(Int.self, forKey: .startBPM)) ?? startBPM
        targetBPM = (try? c.decodeIfPresent(Int.self, forKey: .targetBPM)) ?? targetBPM
        stepBPM = (try? c.decodeIfPresent(Int.self, forKey: .stepBPM)) ?? stepBPM
        everyCycles = (try? c.decodeIfPresent(Int.self, forKey: .everyCycles)) ?? everyCycles
    }
}

extension RandomSettings {
    private enum CodingKeys: String, CodingKey {
        case enabled, categories, everyCycles
    }

    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? enabled
        // Decode categories one by one so an unknown category doesn't discard the whole set.
        if var list = try? c.nestedUnkeyedContainer(forKey: .categories) {
            var decoded: Set<RudimentCategory> = []
            while !list.isAtEnd {
                if let category = try? list.decode(RudimentCategory.self) {
                    decoded.insert(category)
                } else {
                    _ = try? list.decode(String.self)
                }
            }
            categories = decoded
        }
        everyCycles = (try? c.decodeIfPresent(Int.self, forKey: .everyCycles)) ?? everyCycles
    }
}

extension PracticeSettings {
    private enum CodingKeys: String, CodingKey {
        case drumSoundOn, drumVolume, metronomeOn, metronomeSound, metronomeVolume, accentFirstBeat
        case subdivisionClicks, handMode, countInBeats, autoFlipEvery, accel, random, visualBlink
        case keepScreenOn, postureReminderMinutes, postureReminderSound, groove, backingVolume, inputOffsetMs
        case challengeInput, micSensitivity, micEchoCancellation, micOffsetMs
    }

    /// Tolerant decoding: settings saved by older versions keep their values and new keys get defaults.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func load<T: Decodable>(_ key: CodingKeys, into value: inout T) {
            if let decoded = try? c.decodeIfPresent(T.self, forKey: key) { value = decoded }
        }
        load(.drumSoundOn, into: &drumSoundOn)
        load(.drumVolume, into: &drumVolume)
        load(.metronomeOn, into: &metronomeOn)
        load(.metronomeSound, into: &metronomeSound)
        load(.metronomeVolume, into: &metronomeVolume)
        load(.accentFirstBeat, into: &accentFirstBeat)
        load(.subdivisionClicks, into: &subdivisionClicks)
        load(.handMode, into: &handMode)
        load(.countInBeats, into: &countInBeats)
        load(.autoFlipEvery, into: &autoFlipEvery)
        load(.accel, into: &accel)
        load(.random, into: &random)
        load(.visualBlink, into: &visualBlink)
        load(.keepScreenOn, into: &keepScreenOn)
        load(.postureReminderMinutes, into: &postureReminderMinutes)
        load(.postureReminderSound, into: &postureReminderSound)
        load(.groove, into: &groove)
        load(.backingVolume, into: &backingVolume)
        load(.inputOffsetMs, into: &inputOffsetMs)
        load(.challengeInput, into: &challengeInput)
        load(.micSensitivity, into: &micSensitivity)
        load(.micEchoCancellation, into: &micEchoCancellation)
        load(.micOffsetMs, into: &micOffsetMs)
    }
}

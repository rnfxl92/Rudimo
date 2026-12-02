import Foundation
import RudimoAudio




enum ChallengeInput: String, Codable, CaseIterable, Identifiable, Sendable {
    case touch, microphone

    var id: String { rawValue }

    var title: String {
        switch self {
        case .touch: String(localized: "화면 패드")
        case .microphone: String(localized: "마이크")
        }
    }
}

enum NotationStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    // In picker order: staff notation comes first and is the default.
    case staff, sticking, highway

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sticking: String(localized: "스티킹")
        case .staff: String(localized: "악보")
        case .highway: String(localized: "하이웨이")
        }
    }
}

/// How fast notes fall on the highway. Set as the time a note is visible before it reaches the hit
/// line (like a rhythm game's scroll speed), so it reads the same at every tempo.
enum HighwaySpeed: String, Codable, CaseIterable, Identifiable, Sendable {
    case slow, normal, fast

    var id: String { rawValue }

    var title: String {
        switch self {
        case .slow: String(localized: "느리게")
        case .normal: String(localized: "보통")
        case .fast: String(localized: "빠르게")
        }
    }

    /// Seconds from appearing at the top to reaching the hit line.
    var visibleSeconds: Double {
        switch self {
        case .slow: 1.4
        case .normal: 0.9
        case .fast: 0.6
        }
    }

    static let maxLookaheadBeats = 8.0
    /// Half a beat, so the speeds still differ at slow tempos.
    static let minLookaheadBeats = 0.5

    /// Beats visible ahead of the hit line at `bpm`, kept within what the highway can draw.
    func lookaheadBeats(bpm: Double) -> Double {
        min(Self.maxLookaheadBeats, max(Self.minLookaheadBeats, visibleSeconds * max(bpm, 1) / 60))
    }
}

struct GapClickSettings: Codable, Equatable, Sendable {
    var enabled = false
    var playCycles = 2
    var muteCycles = 2
    var mutesGuide = true

    init() {}

    private enum CodingKeys: String, CodingKey { case enabled, playCycles, muteCycles, mutesGuide }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? enabled
        playCycles = (try? c.decodeIfPresent(Int.self, forKey: .playCycles)) ?? playCycles
        muteCycles = (try? c.decodeIfPresent(Int.self, forKey: .muteCycles)) ?? muteCycles
        mutesGuide = (try? c.decodeIfPresent(Bool.self, forKey: .mutesGuide)) ?? mutesGuide
    }
}

/// What a foot pedal does. Page-turner pedals send arrow or Page Up/Down keys.
enum PedalAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, playStop, tempoUp, tempoDown, tempoUp5, tempoDown5, tapTempo, nextRudiment, previousRudiment, flip

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: String(localized: "없음")
        case .playStop: String(localized: "재생 / 정지")
        case .tempoUp: String(localized: "템포 +1")
        case .tempoDown: String(localized: "템포 −1")
        case .tempoUp5: String(localized: "템포 +5")
        case .tempoDown5: String(localized: "템포 −5")
        case .tapTempo: String(localized: "탭 템포")
        case .nextRudiment: String(localized: "다음 루디먼트")
        case .previousRudiment: String(localized: "이전 루디먼트")
        case .flip: String(localized: "좌우 전환")
        }
    }
}

/// Pedal mode: plain arrow and Page Up/Down keys drive the practice screen instead of moving focus.
struct PedalSettings: Codable, Equatable, Sendable {
    var enabled = false
    /// ← ↑ Page Up: the left pedal of a two-pedal page turner.
    var left: PedalAction = .playStop
    /// → ↓ Page Down.
    var right: PedalAction = .tempoUp

    init() {}

    private enum CodingKeys: String, CodingKey { case enabled, left, right }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? enabled
        left = (try? c.decodeIfPresent(PedalAction.self, forKey: .left)) ?? left
        right = (try? c.decodeIfPresent(PedalAction.self, forKey: .right)) ?? right
    }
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
    /// Accent of each beat of a metronome bar.
    var clickAccents = ClickAccents()
    var subdivision: Subdivision = .quarters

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
    /// Pad hit sounds during a challenge and the result screen's effects.
    var gameSounds = true
    var pedal = PedalSettings()

    var gapClick = GapClickSettings()
    var notationStyle: NotationStyle = .staff
    var highwaySpeed: HighwaySpeed = .normal
    /// Tempo scale applied to routine steps, in percent.
    var routineTempoPercent = 100

    // Daily practice reminder
    var reminderEnabled = false
    var reminderHour = 19
    var reminderMinute = 0

    /// Raised when a default changes in a way a saved value can't be told from a choice; see `init(from:)`.
    var schemaVersion = PracticeSettings.currentSchemaVersion
    static let currentSchemaVersion = 2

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
                } else if (try? list.superDecoder()) == nil {
                    // superDecoder() consumes any element type; if even that fails the container
                    // can't advance, so stop instead of spinning on the same element.
                    break
                }
            }
            categories = decoded
        }
        everyCycles = (try? c.decodeIfPresent(Int.self, forKey: .everyCycles)) ?? everyCycles
    }
}

extension PracticeSettings {
    private enum CodingKeys: String, CodingKey {
        case drumSoundOn, drumVolume, metronomeOn, metronomeSound, metronomeVolume, clickAccents
        case subdivision, handMode, countInBeats, autoFlipEvery, accel, random, visualBlink
        case keepScreenOn, postureReminderMinutes, postureReminderSound, groove, backingVolume, inputOffsetMs
        case challengeInput, micSensitivity, micEchoCancellation, micOffsetMs, gameSounds, pedal
        case gapClick, notationStyle, highwaySpeed, routineTempoPercent
        case reminderEnabled, reminderHour, reminderMinute
        case schemaVersion
    }

    private enum LegacyKeys: String, CodingKey { case accentFirstBeat, subdivisionClicks }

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
        load(.clickAccents, into: &clickAccents)
        load(.subdivision, into: &subdivision)
        // Settings from before the accent editor: a first-beat accent switch and an 8th-note click switch.
        if let legacy = try? decoder.container(keyedBy: LegacyKeys.self) {
            if !c.contains(.clickAccents), (try? legacy.decodeIfPresent(Bool.self, forKey: .accentFirstBeat)) == false {
                clickAccents = ClickAccents(levels: [.normal])
            }
            if !c.contains(.subdivision), (try? legacy.decodeIfPresent(Bool.self, forKey: .subdivisionClicks)) == true {
                subdivision = .eighths
            }
        }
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
        load(.gameSounds, into: &gameSounds)
        load(.pedal, into: &pedal)
        load(.gapClick, into: &gapClick)
        load(.notationStyle, into: &notationStyle)
        // Version 1 defaulted to sticking and saved it along with every other setting, so a saved
        // "sticking" may never have been chosen. Staff notation became the default in version 2: move
        // those over once. This value is saved back as version 2, so sticking picked afterwards stays.
        let savedVersion = (try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 1
        if savedVersion < 2, notationStyle == .sticking { notationStyle = .staff }
        load(.highwaySpeed, into: &highwaySpeed)
        load(.routineTempoPercent, into: &routineTempoPercent)
        load(.reminderEnabled, into: &reminderEnabled)
        load(.reminderHour, into: &reminderHour)
        load(.reminderMinute, into: &reminderMinute)
    }
}

extension MixSettings {
    init(_ settings: PracticeSettings) {
        self.init()
        drumOn = settings.drumSoundOn
        drumVolume = Float(settings.drumVolume)
        metronomeOn = settings.metronomeOn
        metronomeVolume = Float(settings.metronomeVolume)
        clickAccents = settings.clickAccents
        subdivision = settings.subdivision
        handMode = settings.handMode
        groove = settings.groove
        backingVolume = Float(settings.backingVolume)
    }
}

import Foundation

public enum HandMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case both, rightOnly, leftOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .both: String(localized: "양손")
        case .rightOnly: String(localized: "오른손만")
        case .leftOnly: String(localized: "왼손만")
        }
    }

    public func plays(_ hand: Hand) -> Bool {
        switch self {
        case .both: true
        case .rightOnly: hand == .right
        case .leftOnly: hand == .left
        }
    }
}

public enum MetronomeSound: String, Codable, CaseIterable, Identifiable, Sendable {
    case click, woodblock, beep, hihat

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .click: String(localized: "클릭")
        case .woodblock: String(localized: "우드블록")
        case .beep: String(localized: "비프")
        case .hihat: String(localized: "하이햇")
        }
    }
}

/// How loud the metronome clicks one beat. Tapping a beat in the editor steps through them in this order.
public enum ClickLevel: Int, Codable, CaseIterable, Identifiable, Sendable {
    case strong, normal, soft, mute

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .strong: String(localized: "강")
        case .normal: String(localized: "보통")
        case .soft: String(localized: "약")
        case .mute: String(localized: "무음")
        }
    }

    public var next: ClickLevel { ClickLevel(rawValue: (rawValue + 1) % ClickLevel.allCases.count) ?? .strong }

    /// Click sample and gain factor, or nil for a silent beat.
    var click: (sound: SoundID, gain: Float)? {
        switch self {
        case .strong: (.metronomeAccent, 1)
        case .normal: (.metronome, 1)
        case .soft: (.metronome, 0.45)
        case .mute: nil
        }
    }
}

/// The metronome's accent on each beat of a bar. Stored in one integer (2 bits per beat) so the audio
/// thread can take a new value without allocating or freeing memory.
public struct ClickAccents: Equatable, Sendable {
    public static let maxBeats = 8
    /// Bar lengths the editor offers; 0 means the bar is the rudiment's cycle.
    public static let barChoices = [0, 2, 3, 4, 5, 6, 7, 8]

    /// Beats per bar, or 0 to start a bar wherever the rudiment's cycle starts.
    public var barBeats: Int {
        didSet { barBeats = Self.barChoices.contains(barBeats) ? barBeats : 0 }
    }
    private var packed: UInt16 = 0

    /// Beat 1 strong, the rest normal, bars following the rudiment: the classic first-beat accent.
    public init(barBeats: Int = 0, levels: [ClickLevel] = [.strong]) {
        self.barBeats = Self.barChoices.contains(barBeats) ? barBeats : 0
        for beat in 0..<Self.maxBeats {
            self[beat] = beat < levels.count ? levels[beat] : .normal
        }
    }

    /// Level of a beat of the bar (0-based), wrapping past the last stored beat.
    public subscript(beat: Int) -> ClickLevel {
        get {
            let shift = UInt16((beat % Self.maxBeats + Self.maxBeats) % Self.maxBeats * 2)
            return ClickLevel(rawValue: Int((packed >> shift) & 0b11)) ?? .normal
        }
        set {
            let shift = UInt16((beat % Self.maxBeats + Self.maxBeats) % Self.maxBeats * 2)
            packed = (packed & ~(0b11 << shift)) | (UInt16(newValue.rawValue) << shift)
        }
    }

    /// The beat of the bar that a cycle's `beat` falls on, given the beats played before the cycle.
    func barBeat(cycleBeat beat: Int, beatsBefore: Int) -> Int {
        barBeats == 0 ? beat : (beatsBefore + beat) % barBeats
    }
}

extension ClickAccents: Codable {
    private enum CodingKeys: String, CodingKey { case barBeats, levels }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let levels = (try? c.decodeIfPresent([ClickLevel].self, forKey: .levels)) ?? [.strong]
        self.init(barBeats: (try? c.decodeIfPresent(Int.self, forKey: .barBeats)) ?? 0, levels: levels)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(barBeats, forKey: .barBeats)
        try c.encode((0..<Self.maxBeats).map { self[$0] }, forKey: .levels)
    }
}

/// What the metronome plays inside each beat besides the beat itself.
public enum Subdivision: String, Codable, CaseIterable, Identifiable, Sendable {
    case quarters, eighths, offbeats, triplets, shuffle, sixteenths, sixteenthOffbeats, sextuplets

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .quarters: String(localized: "없음 (4분음표)")
        case .eighths: String(localized: "8분음표")
        case .offbeats: String(localized: "엇박 (&)")
        case .triplets: String(localized: "셋잇단")
        case .shuffle: String(localized: "셔플 (1 · a)")
        case .sixteenths: String(localized: "16분음표")
        case .sixteenthOffbeats: String(localized: "16분 엇박 (e · a)")
        case .sextuplets: String(localized: "6잇단")
        }
    }

    /// Equal slots the beat is split into.
    public var slots: Int {
        switch self {
        case .quarters: 1
        case .eighths, .offbeats: 2
        case .triplets, .shuffle: 3
        case .sixteenths, .sixteenthOffbeats: 4
        case .sextuplets: 6
        }
    }

    /// Whether `slot` clicks. Slot 0 is the beat itself; only the offbeat patterns leave it silent.
    public func clicks(_ slot: Int) -> Bool {
        switch self {
        case .offbeats: slot == 1
        case .shuffle: slot != 1
        case .sixteenthOffbeats: slot % 2 == 1
        case .quarters, .eighths, .triplets, .sixteenths, .sextuplets: slot < slots
        }
    }
}

public enum AccelMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case toTarget, pingPong, free

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .toTarget: String(localized: "목표까지")
        case .pingPong: String(localized: "왕복")
        case .free: String(localized: "자유 (계속 증가)")
        }
    }
}

public struct AccelSettings: Codable, Equatable, Sendable {
    public var enabled = false
    public var mode: AccelMode = .toTarget
    public var startBPM = 60
    public var targetBPM = 120
    public var stepBPM = 2
    public var everyCycles = 4

    public init(enabled: Bool = false, mode: AccelMode = .toTarget, startBPM: Int = 60, targetBPM: Int = 120,
                stepBPM: Int = 2, everyCycles: Int = 4) {
        self.enabled = enabled
        self.mode = mode
        self.startBPM = startBPM
        self.targetBPM = targetBPM
        self.stepBPM = stepBPM
        self.everyCycles = everyCycles
    }
}

extension AccelSettings {
    private enum CodingKeys: String, CodingKey {
        case enabled, mode, startBPM, targetBPM, stepBPM, everyCycles
    }

    public init(from decoder: Decoder) throws {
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

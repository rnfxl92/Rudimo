import Foundation

public enum HandMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case both, rightOnly, leftOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .both: "양손"
        case .rightOnly: "오른손만"
        case .leftOnly: "왼손만"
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
        case .click: "클릭"
        case .woodblock: "우드블록"
        case .beep: "비프"
        case .hihat: "하이햇"
        }
    }
}

public enum AccelMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case toTarget, pingPong, free

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .toTarget: "목표까지"
        case .pingPong: "왕복"
        case .free: "자유 (계속 증가)"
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

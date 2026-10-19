import Foundation

/// All timing inside a pattern is expressed in ticks; one beat (quarter note) = 24 ticks.
/// 24 divides evenly into 8ths (12), 8th triplets (8), 16ths (6), 16th triplets (4) and 32nds (3).
public enum Timing {
    public static let ticksPerBeat = 24
}

public enum Hand: String, Codable, Hashable, Sendable {
    case right = "R"
    case left = "L"

    public var flipped: Hand { self == .right ? .left : .right }
}

public enum Ornament: String, Codable, Hashable, Sendable, CaseIterable {
    case none
    case flam   // one grace note from the opposite hand
    case drag   // two grace notes (diddle) from the opposite hand
    case buzz   // multiple-bounce stroke
}

public struct Stroke: Codable, Hashable, Sendable {
    public var tick: Int
    public var hand: Hand
    public var accent: Bool
    public var ornament: Ornament

    public init(tick: Int, hand: Hand, accent: Bool = false, ornament: Ornament = .none) {
        self.tick = tick
        self.hand = hand
        self.accent = accent
        self.ornament = ornament
    }

    public func flipped(_ flip: Bool) -> Stroke {
        guard flip else { return self }
        var copy = self
        copy.hand = hand.flipped
        return copy
    }
}

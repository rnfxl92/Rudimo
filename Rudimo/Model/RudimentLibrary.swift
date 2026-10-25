import Foundation
import RudimoAudio

enum RudimentLibrary {
    // Note-value units in ticks (see Timing.ticksPerBeat).
    private static let eighth = 12
    private static let eighthTriplet = 8
    private static let sixteenth = 6
    private static let sixteenthTriplet = 4
    private static let thirtySecond = 3

    private struct Definition {
        let number: Int?
        let name: String
        let category: RudimentCategory
        let beats: Int
        let unit: Int
        let pattern: String
        let tempo: Int
    }

    /// The 40 PAS International Drum Rudiments plus a few warm-up / accent studies.
    private static let definitions: [Definition] = [
        // MARK: Roll rudiments
        .init(number: 1, name: "Single Stroke Roll", category: .rolls, beats: 2, unit: sixteenth,
              pattern: "R L R L R L R L", tempo: 90),
        .init(number: 2, name: "Single Stroke Four", category: .rolls, beats: 2, unit: sixteenthTriplet,
              pattern: "R L R L>*3 L R L R>*3", tempo: 80),
        .init(number: 3, name: "Single Stroke Seven", category: .rolls, beats: 4, unit: sixteenthTriplet,
              pattern: "R L R L R L R>*6 L R L R L R L>*6", tempo: 80),
        .init(number: 4, name: "Multiple Bounce Roll", category: .rolls, beats: 2, unit: sixteenth,
              pattern: "Rz Lz Rz Lz Rz Lz Rz Lz", tempo: 70),
        .init(number: 5, name: "Triple Stroke Roll", category: .rolls, beats: 2, unit: sixteenthTriplet,
              pattern: "R R R L L L R R R L L L", tempo: 70),
        .init(number: 6, name: "Double Stroke Open Roll", category: .rolls, beats: 2, unit: sixteenth,
              pattern: "R R L L R R L L", tempo: 80),
        .init(number: 7, name: "Five Stroke Roll", category: .rolls, beats: 2, unit: thirtySecond,
              pattern: "R R L L R>*4 L L R R L>*4", tempo: 70),
        .init(number: 8, name: "Six Stroke Roll", category: .rolls, beats: 2, unit: thirtySecond,
              pattern: "R>*2 L L R R L>*2 R>*2 L L R R L>*2", tempo: 70),
        .init(number: 9, name: "Seven Stroke Roll", category: .rolls, beats: 4, unit: sixteenthTriplet,
              pattern: "L L R R L L R>*6 R R L L R R L>*6", tempo: 70),
        .init(number: 10, name: "Nine Stroke Roll", category: .rolls, beats: 4, unit: thirtySecond,
              pattern: "R R L L R R L L R>*8 L L R R L L R R L>*8", tempo: 70),
        .init(number: 11, name: "Ten Stroke Roll", category: .rolls, beats: 2, unit: thirtySecond,
              pattern: "R R L L R R L L R>*2 L>*6", tempo: 70),
        .init(number: 12, name: "Eleven Stroke Roll", category: .rolls, beats: 4, unit: thirtySecond,
              pattern: "R R L L R R L L R R L>*6 L L R R L L R R L L R>*6", tempo: 70),
        .init(number: 13, name: "Thirteen Stroke Roll", category: .rolls, beats: 2, unit: thirtySecond,
              pattern: "R R L L R R L L R R L L R>*4", tempo: 70),
        .init(number: 14, name: "Fifteen Stroke Roll", category: .rolls, beats: 4, unit: thirtySecond,
              pattern: "R R L L R R L L R R L L R R L>*2 L L R R L L R R L L R R L L R>*2", tempo: 70),
        .init(number: 15, name: "Seventeen Stroke Roll", category: .rolls, beats: 3, unit: thirtySecond,
              pattern: "R R L L R R L L R R L L R R L L R>*8", tempo: 70),

        // MARK: Diddle rudiments
        .init(number: 16, name: "Single Paradiddle", category: .diddles, beats: 2, unit: sixteenth,
              pattern: "R> L R R L> R L L", tempo: 90),
        .init(number: 17, name: "Double Paradiddle", category: .diddles, beats: 2, unit: sixteenthTriplet,
              pattern: "R> L R L R R L> R L R L L", tempo: 80),
        .init(number: 18, name: "Triple Paradiddle", category: .diddles, beats: 4, unit: sixteenth,
              pattern: "R> L R L R L R R L> R L R L R L L", tempo: 90),
        .init(number: 19, name: "Single Paradiddle-Diddle", category: .diddles, beats: 2, unit: sixteenthTriplet,
              pattern: "R> L R R L L L> R L L R R", tempo: 80),

        // MARK: Flam rudiments
        .init(number: 20, name: "Flam", category: .flams, beats: 2, unit: eighth,
              pattern: "fR fL fR fL", tempo: 80),
        .init(number: 21, name: "Flam Accent", category: .flams, beats: 2, unit: eighthTriplet,
              pattern: "fR> L R fL> R L", tempo: 80),
        .init(number: 22, name: "Flam Tap", category: .flams, beats: 2, unit: sixteenth,
              pattern: "fR> R fL> L fR> R fL> L", tempo: 80),
        .init(number: 23, name: "Flamacue", category: .flams, beats: 2, unit: sixteenth,
              pattern: "fR L> R L fR*4", tempo: 80),
        .init(number: 24, name: "Flam Paradiddle", category: .flams, beats: 2, unit: sixteenth,
              pattern: "fR> L R R fL> R L L", tempo: 80),
        .init(number: 25, name: "Single Flammed Mill", category: .flams, beats: 2, unit: sixteenth,
              pattern: "fR> R L R fL> L R L", tempo: 80),
        .init(number: 26, name: "Flam Paradiddle-Diddle", category: .flams, beats: 2, unit: sixteenthTriplet,
              pattern: "fR> L R R L L fL> R L L R R", tempo: 80),
        .init(number: 27, name: "Pataflafla", category: .flams, beats: 2, unit: sixteenth,
              pattern: "fR> L R fL> fR> L R fL>", tempo: 70),
        .init(number: 28, name: "Swiss Army Triplet", category: .flams, beats: 2, unit: sixteenthTriplet,
              pattern: "fR> R L fR> R L fR> R L fR> R L", tempo: 80),
        .init(number: 29, name: "Inverted Flam Tap", category: .flams, beats: 2, unit: sixteenth,
              pattern: "fR> L fL> R fR> L fL> R", tempo: 80),
        .init(number: 30, name: "Flam Drag", category: .flams, beats: 2, unit: sixteenthTriplet,
              pattern: "fR>*2 L L R*2 fR>*2 L L R*2", tempo: 70),

        // MARK: Drag rudiments
        .init(number: 31, name: "Drag", category: .drags, beats: 2, unit: eighth,
              pattern: "dR dL dR dL", tempo: 80),
        .init(number: 32, name: "Single Drag Tap", category: .drags, beats: 2, unit: eighth,
              pattern: "dR L> dL R>", tempo: 80),
        .init(number: 33, name: "Double Drag Tap", category: .drags, beats: 2, unit: eighthTriplet,
              pattern: "dR dR L> dL dL R>", tempo: 70),
        .init(number: 34, name: "Lesson 25", category: .drags, beats: 2, unit: sixteenth,
              pattern: "dR L R>*2 dL R L>*2", tempo: 80),
        .init(number: 35, name: "Single Dragadiddle", category: .drags, beats: 2, unit: thirtySecond,
              pattern: "R> R L*2 R*2 R*2 L> L R*2 L*2 L*2", tempo: 70),
        .init(number: 36, name: "Drag Paradiddle #1", category: .drags, beats: 3, unit: sixteenth,
              pattern: "R>*2 dR L R R L>*2 dL R L L", tempo: 70),
        .init(number: 37, name: "Drag Paradiddle #2", category: .drags, beats: 4, unit: sixteenth,
              pattern: "R>*2 dR*2 dR L R R L>*2 dL*2 dL R L L", tempo: 70),
        .init(number: 38, name: "Single Ratamacue", category: .drags, beats: 2, unit: sixteenthTriplet,
              pattern: "dR L R L>*3 dL R L R>*3", tempo: 70),
        .init(number: 39, name: "Double Ratamacue", category: .drags, beats: 3, unit: sixteenthTriplet,
              pattern: "dR*3 dR L R L>*3 dL*3 dL R L R>*3", tempo: 70),
        .init(number: 40, name: "Triple Ratamacue", category: .drags, beats: 4, unit: sixteenthTriplet,
              pattern: "dR*3 dR*3 dR L R L>*3 dL*3 dL*3 dL R L R>*3", tempo: 70),

        // MARK: Warm-ups and accent studies
        .init(number: nil, name: "Eights (8 per hand)", category: .warmups, beats: 4, unit: sixteenth,
              pattern: "R R R R R R R R L L L L L L L L", tempo: 90),
        .init(number: nil, name: "Fours (4 per hand)", category: .warmups, beats: 2, unit: sixteenth,
              pattern: "R R R R L L L L", tempo: 90),
        .init(number: nil, name: "Doubles in 8ths", category: .warmups, beats: 2, unit: eighth,
              pattern: "R R L L", tempo: 90),
        .init(number: nil, name: "Accent on 1 (16ths)", category: .warmups, beats: 2, unit: sixteenth,
              pattern: "R> L R L L> R L R", tempo: 90),
        .init(number: nil, name: "Accent on e (16ths)", category: .warmups, beats: 2, unit: sixteenth,
              pattern: "R L> R L L R> L R", tempo: 90),
        .init(number: nil, name: "Accent on & (16ths)", category: .warmups, beats: 2, unit: sixteenth,
              pattern: "R L R> L L R L> R", tempo: 90),
        .init(number: nil, name: "Accent on a (16ths)", category: .warmups, beats: 2, unit: sixteenth,
              pattern: "R L R L> L R L R>", tempo: 90),
        .init(number: nil, name: "Triplet Accents", category: .warmups, beats: 2, unit: eighthTriplet,
              pattern: "R> L R L> R L", tempo: 90),
        // The accent moves through a group of three...
        .init(number: nil, name: "Accent on & (Triplets)", category: .warmups, beats: 2, unit: eighthTriplet,
              pattern: "R L> R L R> L", tempo: 90),
        .init(number: nil, name: "Accent on a (Triplets)", category: .warmups, beats: 2, unit: eighthTriplet,
              pattern: "R L R> L R L>", tempo: 90),
        // ...and two accents sit next to each other or apart, in groups of four and of three.
        .init(number: nil, name: "Double Accents 1-2 (16ths)", category: .warmups, beats: 2, unit: sixteenth,
              pattern: "R> L> R L L> R> L R", tempo: 85),
        .init(number: nil, name: "Double Accents 2-3 (16ths)", category: .warmups, beats: 2, unit: sixteenth,
              pattern: "R L> R> L L R> L> R", tempo: 85),
        .init(number: nil, name: "Double Accents 3-4 (16ths)", category: .warmups, beats: 2, unit: sixteenth,
              pattern: "R L R> L> L R L> R>", tempo: 85),
        .init(number: nil, name: "Double Accents 1-4 (16ths)", category: .warmups, beats: 2, unit: sixteenth,
              pattern: "R> L R L> L> R L R>", tempo: 85),
        .init(number: nil, name: "Double Accents 1-2 (Triplets)", category: .warmups, beats: 2, unit: eighthTriplet,
              pattern: "R> L> R L> R> L", tempo: 85),
        .init(number: nil, name: "Double Accents 2-3 (Triplets)", category: .warmups, beats: 2, unit: eighthTriplet,
              pattern: "R L> R> L R> L>", tempo: 85),
        .init(number: nil, name: "Double Accents 1-3 (Triplets)", category: .warmups, beats: 2, unit: eighthTriplet,
              pattern: "R> L R> L> R L>", tempo: 85),
        .init(number: nil, name: "Sextuplet Accents", category: .warmups, beats: 2, unit: sixteenthTriplet,
              pattern: "R> L R L R L L> R L R L R", tempo: 80),
        .init(number: nil, name: "Paradiddle Inversions", category: .warmups, beats: 4, unit: sixteenth,
              pattern: "R> L R R L> R L L R> R L R L> L R L", tempo: 80),
    ]

    static let all: [Rudiment] = definitions.map { def in
        let parsed: (strokes: [Stroke], ticks: Int)
        do {
            parsed = try PatternParser.parse(def.pattern, unit: def.unit)
        } catch {
            fatalError("Invalid pattern for \(def.name): \(error)")
        }
        precondition(parsed.ticks == def.beats * Timing.ticksPerBeat,
                     "\(def.name): pattern length \(parsed.ticks) ≠ \(def.beats) beats")
        let slug = def.name.lowercased()
            .replacingOccurrences(of: "#", with: "")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined(separator: "-")
        return Rudiment(id: "builtin.\(slug)", number: def.number, name: def.name,
                        category: def.category, beats: def.beats, strokes: parsed.strokes,
                        defaultTempo: def.tempo)
    }
}

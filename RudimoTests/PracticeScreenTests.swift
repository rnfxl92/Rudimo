import SwiftUI
import UIKit
import XCTest
@testable import Rudimo
@testable import RudimoAudio

final class RudimentGuideTests: XCTestCase {
    func testEveryBuiltInRudimentHasAGuide() {
        for rudiment in RudimentLibrary.all {
            let guide = rudiment.guide
            XCTAssertNotNil(guide, rudiment.id)
            for text in [guide?.summary, guide?.technique, guide?.practice] {
                XCTAssertFalse((text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, rudiment.id)
            }
        }
        // No guide is left behind under an id the library no longer has.
        XCTAssertEqual(Set(RudimentGuides.byID.keys), Set(RudimentLibrary.all.map(\.id)))
    }

    func testEveryGuideIntroducesItsOwnRudiment() {
        let summaries = RudimentLibrary.all.compactMap { $0.guide?.summary }
        XCTAssertEqual(Set(summaries).count, summaries.count)
    }

    func testRudimentsTheUserMadeHaveNoGuide() {
        let custom = Rudiment(id: "custom.1", number: nil, name: "Mine", category: .custom, beats: 1, strokes: [])
        XCTAssertNil(custom.guide)
    }
}

final class NotationDefaultTests: XCTestCase {
    private func decode(_ json: String) throws -> PracticeSettings {
        try JSONDecoder().decode(PracticeSettings.self, from: Data(json.utf8))
    }

    func testStaffNotationIsTheDefaultAndComesFirst() {
        XCTAssertEqual(PracticeSettings().notationStyle, .staff)
        XCTAssertEqual(NotationStyle.allCases, [.staff, .sticking, .highway])
    }

    func testStickingSavedWhileItWasTheDefaultMovesToStaff() throws {
        XCTAssertEqual(try decode(#"{"notationStyle":"sticking"}"#).notationStyle, .staff)
        XCTAssertEqual(try decode("{}").notationStyle, .staff)
        // The highway was never a default, so a saved one is a choice.
        XCTAssertEqual(try decode(#"{"notationStyle":"highway"}"#).notationStyle, .highway)
    }

    func testStickingChosenAfterwardsIsKept() throws {
        var settings = try decode(#"{"notationStyle":"sticking"}"#)
        XCTAssertEqual(settings.schemaVersion, PracticeSettings.currentSchemaVersion)
        settings.notationStyle = .sticking
        let saved = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(PracticeSettings.self, from: saved).notationStyle, .sticking)
    }
}

final class PracticeLayoutTests: XCTestCase {
    func testChipsWrapToTheNextRowWhenTheyDoNotFit() {
        let sizes = [CGSize(width: 100, height: 30), CGSize(width: 120, height: 30), CGSize(width: 90, height: 36)]
        let result = FlowLayout.arrange(sizes: sizes, width: 240, spacing: 8)
        XCTAssertEqual(result.origins, [CGPoint(x: 0, y: 0), CGPoint(x: 108, y: 0), CGPoint(x: 0, y: 38)])
        XCTAssertEqual(result.size, CGSize(width: 228, height: 74))
        // A chip wider than the row keeps a row to itself instead of being dropped.
        XCTAssertEqual(FlowLayout.arrange(sizes: [CGSize(width: 300, height: 30)], width: 240, spacing: 8).origins, [.zero])
        XCTAssertEqual(FlowLayout.arrange(sizes: [], width: 240, spacing: 8).size, .zero)
    }

    func testBeatsWrapIntoEvenRows() {
        XCTAssertEqual(BeatGridLayout.columns(fitting: 3, count: 4), 2)   // 2 + 2, not 3 + 1
        XCTAssertEqual(BeatGridLayout.columns(fitting: 4, count: 4), 4)
        XCTAssertEqual(BeatGridLayout.columns(fitting: 2, count: 3), 2)
        XCTAssertEqual(BeatGridLayout.columns(fitting: 1, count: 3), 1)
        XCTAssertEqual(BeatGridLayout.columns(fitting: 0, count: 2), 1)
        XCTAssertEqual(BeatGridLayout.columns(fitting: 5, count: 0), 1)
    }

    func testTheHighwayTakesAShortScreenByItself() {
        // A portrait phone: the card takes what is left under the header and ends 12 pt above the bar.
        XCTAssertEqual(PracticeView.highwayLayout(visible: 700, header: 40, padding: 16, spacing: 16), .card(height: 616))
        // Just enough for the pickers, the sticking and a highway under them.
        XCTAssertEqual(PracticeView.highwayLayout(visible: 384, header: 40, padding: 16, spacing: 16), .card(height: 300))
        // A landscape phone (272 pt between the bars on a Pro Max): the card can't fit under the
        // header, so the highway alone gets the screen's height, 8 pt clear above and below.
        XCTAssertEqual(PracticeView.highwayLayout(visible: 272, header: 18, padding: 16, spacing: 16), .alone(highway: 256))
        // Never so short that the lanes have nothing to show.
        XCTAssertEqual(PracticeView.highwayLayout(visible: 150, header: 18, padding: 16, spacing: 16), .alone(highway: 180))
        // A tall header (large text, a long name in random mode) leaves the card too little on any
        // screen: the highway takes the screen then as well.
        XCTAssertEqual(PracticeView.highwayLayout(visible: 500, header: 250, padding: 16, spacing: 16), .alone(highway: 484))
        // A header that gains a line while playing (random mode names the next rudiment) can push the
        // card under 300 pt once. Losing the line again doesn't turn the layout back: the highway keeps
        // the screen until the card would fit with room to spare.
        XCTAssertEqual(PracticeView.highwayLayout(visible: 400, header: 40, padding: 16, spacing: 16), .card(height: 316))
        XCTAssertEqual(PracticeView.highwayLayout(visible: 400, header: 64, padding: 16, spacing: 16), .alone(highway: 384))
        XCTAssertEqual(PracticeView.highwayLayout(visible: 400, header: 40, padding: 16, spacing: 16, wasAlone: true),
                       .alone(highway: 384))
        XCTAssertEqual(PracticeView.highwayLayout(visible: 700, header: 40, padding: 16, spacing: 16, wasAlone: true),
                       .card(height: 616))
    }
}

final class StaffMetricsTests: XCTestCase {
    func testHeadroomHoldsWhatIsDrawnAboveTheStaff() {
        let space: CGFloat = 8
        // A tuplet number sits above an accent in its group: the stem, the number's rise and half its height.
        let busy = StaffMetrics(space: space, hasAccents: true, hasTuplets: true)
        XCTAssertGreaterThanOrEqual(busy.headroom, space * (StaffMetrics.stemRise + StaffMetrics.tupletRise(accented: true) + 0.65))
        let accented = StaffMetrics(space: space, hasAccents: true, hasTuplets: false)
        XCTAssertGreaterThanOrEqual(accented.headroom, space * (StaffMetrics.stemRise + StaffMetrics.accentRise + 0.45))
        // Plain patterns don't keep room for marks they never draw.
        let plain = StaffMetrics(space: space, hasAccents: false, hasTuplets: false)
        XCTAssertLessThan(plain.headroom, accented.headroom)
        XCTAssertLessThan(accented.headroom, busy.headroom)
    }

    func testCellIsAsTallAsItsContent() {
        let metrics = StaffMetrics(space: 8, hasAccents: true, hasTuplets: true)
        XCTAssertEqual(metrics.firstLine, metrics.headroom)
        // Headroom, four staff spaces, then the sticking letters two spaces under the last line.
        XCTAssertEqual(metrics.height, metrics.headroom + 8 * 4 + 8 * 3.2, accuracy: 0.001)
    }
}

final class HandColorTests: XCTestCase {
    private func components(_ color: Color, _ style: UIUserInterfaceStyle) -> [CGFloat] {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r, g, b]
    }

    /// WCAG contrast ratio against white.
    private func contrastOnWhite(_ rgb: [CGFloat]) -> CGFloat {
        let linear = rgb.map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 1.05 / (0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2] + 0.05)
    }

    func testHandsUseTheSongStageColorsOnDarkBackgrounds() {
        for (hand, expected) in [(Hand.left, [0.40, 0.94, 0.84]), (Hand.right, [1, 0.64, 0.43])] {
            for (value, wanted) in zip(components(hand.color, .dark), expected) {
                XCTAssertEqual(Double(value), wanted, accuracy: 0.01, hand.rawValue)
            }
        }
    }

    func testHandColorsStayReadableOnLightBackgrounds() {
        for hand in [Hand.left, .right] {
            // 4.5:1 is the WCAG AA minimum for small text; the staff prints these letters at 12 pt.
            XCTAssertGreaterThanOrEqual(contrastOnWhite(components(hand.color, .light)), 4.5, hand.rawValue)
        }
        // The same two hues as on the stage: the left hand green-blue, the right hand orange.
        let left = components(Hand.left.color, .light), right = components(Hand.right.color, .light)
        XCTAssertGreaterThan(left[1], left[0])
        XCTAssertGreaterThan(right[0], right[2])
        XCTAssertGreaterThan(right[0], right[1])
    }
}

final class HighwayFieldTests: XCTestCase {
    func testRudimentHighwayKeepsTheSongStageProportions() {
        let size = CGSize(width: 360, height: 500)
        let song = SongNoteHighway.Field(size: size, beatDuration: 0.55)
        // With the same beats on screen, the heads, the gutter and the judgment line are the same.
        let rudiment = HighwayField(size: size, beatDuration: 1, visibleBeats: song.visibleBeats)
        XCTAssertEqual(rudiment.side, song.side)
        XCTAssertEqual(rudiment.gutter, song.gutter)
        XCTAssertEqual(rudiment.targetY, song.targetY)
        XCTAssertEqual(rudiment.receiverSide, song.receiverSide)
        // The song stage's own numbers, written out: the two fields share their code, so comparing them
        // with each other would not notice a changed formula.
        XCTAssertEqual(song.targetY, 440)
        XCTAssertEqual(song.gutter, 30.6, accuracy: 1e-9)
        XCTAssertEqual(song.side, 60.9, accuracy: 1e-9)
        // A beat duration of 1 makes the field count in beats.
        XCTAssertEqual(rudiment.y(Double(song.visibleBeats)), 0, accuracy: 1e-8)
    }

    func testHeadsShrinkWithDenserBeatsButKeepAMinimum() {
        let size = CGSize(width: 360, height: 500)
        let roomy = HighwayField(size: size, beatDuration: 1, visibleBeats: 1.2)
        let dense = HighwayField(size: size, beatDuration: 1, visibleBeats: 3.6)
        let packed = HighwayField(size: size, beatDuration: 1, visibleBeats: 8)
        XCTAssertGreaterThan(roomy.side, dense.side)
        XCTAssertEqual(packed.side, 24)
    }

    func testRepeatedStrokesOfOneHandStayApart() {
        let field = HighwayField(size: CGSize(width: 360, height: 500), beatDuration: 1, visibleBeats: 1.5)
        XCTAssertEqual(field.noteHeight(sameHandGap: 1000), field.side)        // far apart: a full head
        XCTAssertEqual(field.noteHeight(sameHandGap: 40), 24, accuracy: 1e-9)  // 60% of the gap
        XCTAssertEqual(field.noteHeight(sameHandGap: 2), 5)                    // never thinner than 5 pt
    }

    /// A tall highway at the fastest note speed, counted in seconds: 0.6 s from the top edge to the
    /// line, 62 points under it. A full head has left 79 ms after its time.
    private var tallAndFast: HighwayField {
        HighwayField(size: CGSize(width: 700, height: 900), beatDuration: 1, visibleBeats: 0.6)
    }

    func testANoteStaysInViewWhileItCanStillBeHit() {
        let field = tallAndFast
        let head = field.side
        XCTAssertEqual(head, 96)
        XCTAssertEqual(Double((field.size.height - field.targetY + head / 2) / field.speed), 0.0788, accuracy: 0.0001)
        // The scorer gives a hit to a note until 130 ms after its time: until then some of it is in view.
        for late in [0.03, 0.079, 0.1, 0.129] {
            let y = field.noteY(-late, height: head, lateWindow: 0.13)
            XCTAssertLessThan(y - head / 2, field.size.height, "\(late) s after its time")
            XCTAssertGreaterThan(y, field.targetY, "\(late) s after its time")
        }
        // It keeps falling all the way, and has just left when the window closes.
        let ys = stride(from: 0.0, through: 0.13, by: 0.01).map { field.noteY(-$0, height: head, lateWindow: 0.13) }
        XCTAssertEqual(ys, ys.sorted())
        XCTAssertEqual(Set(ys).count, ys.count)
        XCTAssertEqual(ys[0], field.targetY)
        XCTAssertEqual(field.noteY(-0.13, height: head, lateWindow: 0.13) - head / 2, field.size.height, accuracy: 1e-9)
        XCTAssertGreaterThan(field.noteY(-0.2, height: head, lateWindow: 0.13) - head / 2, field.size.height)
        // A flattened head has less of itself to show and leaves sooner: it is held just the same.
        XCTAssertLessThan(field.noteY(-0.129, height: 5, lateWindow: 0.13) - 2.5, field.size.height)
        // A larger input offset moves the window later.
        XCTAssertLessThan(field.noteY(-0.2, height: head, lateWindow: 0.23) - head / 2, field.size.height)
    }

    func testNotesFallAsBeforeWhereTheyStayInViewAnyway() {
        // Before its time a note is where it always was, whatever the window.
        let fast = tallAndFast
        for early in [0.0, 0.05, 0.3, 0.6] {
            XCTAssertEqual(fast.noteY(early, height: fast.side, lateWindow: 0.13), fast.y(early))
        }
        // No window (practice, where a note is gone as it reaches the line): the plain fall.
        XCTAssertEqual(fast.noteY(-0.1, height: fast.side, lateWindow: 0), fast.y(-0.1))
        // Slow notes are still in view when the window closes: nothing changes for them.
        let slow = HighwayField(size: CGSize(width: 390, height: 520), beatDuration: 1, visibleBeats: 1.4)
        XCTAssertGreaterThan(Double((slow.size.height - slow.targetY + slow.side / 2) / slow.speed), 0.13)
        for late in [0.05, 0.13, 0.2, 0.4] {
            XCTAssertEqual(slow.noteY(-late, height: slow.side, lateWindow: 0.13), slow.y(-late))
        }
    }

    func testTheWindowCountsInBeatsOnAFieldThatCountsInBeats() {
        // The rudiment highway's field counts in beats. At 120 BPM, 0.6 s is 1.2 beats and 130 ms 0.26.
        let seconds = tallAndFast
        let beats = HighwayField(size: seconds.size, beatDuration: 1, visibleBeats: 1.2)
        XCTAssertEqual(beats.noteY(-0.2, height: 96, lateWindow: 0.26),
                       seconds.noteY(-0.1, height: 96, lateWindow: 0.13), accuracy: 1e-9)
    }

    func testALateHitsMarkIsWhereTheSlowedNoteWas() {
        let field = tallAndFast
        // 20 ms late: the head was 16.9 points under the line when it was hit, not the 27.9 of a plain fall.
        XCTAssertEqual(field.impactY(-0.02, lateWindow: 0.13) - field.targetY, 16.92, accuracy: 0.01)
        XCTAssertEqual(field.impactY(-0.02, lateWindow: 0.13), field.noteY(-0.02, height: field.side, lateWindow: 0.13))
        // Later hits still stay by the receiver: a third of a head under the line at most.
        XCTAssertEqual(field.impactY(-0.1, lateWindow: 0.13), field.targetY + field.side / 3)
        // Early hits, and a highway that doesn't slow the fall, are as before.
        XCTAssertEqual(field.impactY(0.05, lateWindow: 0.13), field.y(0.05))
        XCTAssertEqual(field.impactY(-0.02) - field.targetY, 27.93, accuracy: 0.01)
    }

    func testSameHandGapsWrapAroundTheCycle() throws {
        // RLRR LRLL in 16ths: 6 ticks apart, 48 ticks long.
        let paradiddle = try XCTUnwrap(RudimentLibrary.all.first { $0.name == "Single Paradiddle" })
        XCTAssertEqual(paradiddle.sameHandGaps, [12, 12, 6, 6, 12, 12, 6, 6])
        // A hand that plays once per cycle next meets itself a cycle later.
        let lone = Rudiment(id: "custom.lone", number: nil, name: "Lone", category: .custom, beats: 2,
                            strokes: [Stroke(tick: 0, hand: .right), Stroke(tick: 6, hand: .left), Stroke(tick: 12, hand: .right)])
        XCTAssertEqual(lone.sameHandGaps, [12, 48, 12])
    }

    func testStickingStripPagesLongPatterns() {
        XCTAssertEqual(StickingStrip.visibleRange(count: 8, activeIndex: 5), 0..<8)
        XCTAssertEqual(StickingStrip.visibleRange(count: 9, activeIndex: 8), 0..<9)
        XCTAssertEqual(StickingStrip.visibleRange(count: 16, activeIndex: 9), 8..<16)
        XCTAssertEqual(StickingStrip.visibleRange(count: 30, activeIndex: 29), 24..<30)
        XCTAssertEqual(StickingStrip.visibleRange(count: 0, activeIndex: 0), 0..<0)
    }
}

final class HighwayFrameTests: XCTestCase {
    private typealias Cycle = PracticeController.CyclePreview

    /// R L R L, a sixteenth apart, in one beat.
    private let singles = Rudiment(id: "custom.singles", number: nil, name: "Singles", category: .custom, beats: 1,
                                   strokes: [Stroke(tick: 0, hand: .right), Stroke(tick: 6, hand: .left),
                                             Stroke(tick: 12, hand: .right), Stroke(tick: 18, hand: .left)])

    private func cycle(_ number: Int, flipped: Bool = false) -> Cycle {
        Cycle(cycle: number, rudiment: singles, flipped: flipped, isGap: false)
    }

    private func frame(passed: Cycle? = nil, passedStretch: Double = 1, cycles: [Cycle], now: Double,
                       isPlaying: Bool = true, stage: Bool = false, judged: [NoteKey: Grade] = [:],
                       horizon: Double = 96, pressTicks: Double = 4) -> HighwayView.Frame {
        HighwayView.frame(passed: passed, passedStretch: passedStretch, cycles: cycles, now: now, horizon: horizon,
                          isPlaying: isPlaying, stage: stage, judged: judged, pressTicks: pressTicks)
    }

    func testPracticeNotesLeaveAtTheLineAndChallengeNotesWhenStruck() {
        let cycles = [cycle(0), cycle(1)]
        // Practice, 7 ticks in: R and L have played, and L only a tick ago.
        let practice = frame(cycles: cycles, now: 7)
        XCTAssertEqual(practice.notes.first?.tick, 12)
        XCTAssertEqual(practice.sounding, [.left])
        // A challenge keeps a note until it is struck, with the right hand or the wrong one.
        let stage = frame(cycles: cycles, now: 7, stage: true,
                          judged: [NoteKey(cycle: 0, strokeIndex: 0): .good, NoteKey(cycle: 0, strokeIndex: 1): .wrongHand])
        XCTAssertEqual(stage.notes.first?.tick, 12)
        XCTAssertTrue(stage.sounding.isEmpty)
        // The stopped preview shows every note, and cycles above the top edge are left out.
        XCTAssertEqual(frame(cycles: cycles, now: -12, isPlaying: false).notes.count, 8)
        XCTAssertEqual(frame(cycles: cycles, now: -12, isPlaying: false, horizon: 20).notes.count, 4)
    }

    func testTheLastStrokeStillLightsItsReceiverAfterTheRepeat() {
        // Two ticks into the next cycle: its R has just played, and so has the L that closed the cycle
        // before, 8 ticks ago. At fast tempos that is well inside the time a receiver stays lit.
        let after = frame(passed: cycle(0), cycles: [cycle(1), cycle(2)], now: 2, pressTicks: 10)
        XCTAssertEqual(after.sounding, [.left, .right])
        // Nothing of the cycle before is drawn in practice.
        XCTAssertEqual(after.notes.first?.tick, 6)
        // Without that cycle only the new one's stroke is known.
        XCTAssertEqual(frame(cycles: [cycle(1), cycle(2)], now: 2, pressTicks: 10).sounding, [.right])
    }

    func testANoteOfTheCycleBeforeStaysInReachOfALateHit() {
        // A challenge, one tick into cycle 1. Of cycle 0, two notes were struck, one went by, and the
        // last one, 7 ticks ago, has not been judged yet.
        let judged: [NoteKey: Grade] = [NoteKey(cycle: 0, strokeIndex: 0): .perfect, NoteKey(cycle: 0, strokeIndex: 1): .good,
                                        NoteKey(cycle: 0, strokeIndex: 2): .miss]
        let shown = frame(passed: cycle(0), cycles: [cycle(1)], now: 1, stage: true, judged: judged)
        let before = shown.notes.filter { $0.tick < 0 }
        XCTAssertEqual(before.map(\.tick), [-12, -6])
        XCTAssertEqual(before.map(\.missed), [true, false])
        XCTAssertEqual(before.map(\.stroke.hand), [.right, .left])
        XCTAssertEqual(shown.notes.filter { $0.tick >= 0 }.count, 4)
    }

    func testSameHandGapsFollowTheCyclesAroundThem() {
        // Repeating as it is, each hand plays every 12 ticks.
        XCTAssertEqual(singles.sameHandGaps, [12, 12, 12, 12])
        // The lead switches for the next cycle: its first stroke is this cycle's last hand again.
        XCTAssertEqual(singles.sameHandGaps(flipped: false, before: (singles, false), after: (singles, true)), [12, 12, 12, 6])
        // The same boundary seen from the switched cycle, drawn L R L R.
        XCTAssertEqual(singles.sameHandGaps(flipped: true, before: (singles, false), after: (singles, true)), [6, 12, 12, 12])
        // At the start and the end of a run nothing is played around the cycle.
        let lone = Rudiment(id: "custom.lone", number: nil, name: "Lone", category: .custom, beats: 2,
                            strokes: [Stroke(tick: 0, hand: .right), Stroke(tick: 6, hand: .left), Stroke(tick: 12, hand: .right)])
        XCTAssertEqual(lone.sameHandGaps(flipped: false, before: nil, after: nil), [12, 48, 12])
        // Another pattern follows: its first left-hand stroke is 42 ticks after this one's.
        XCTAssertEqual(lone.sameHandGaps(flipped: false, before: nil, after: (singles, true)), [12, 42, 12])
    }

    func testHeadsStayApartWhereTheLeadSwitches() {
        // Auto-flip: after R L R L the next cycles are drawn L R L R.
        let preview = frame(cycles: [cycle(0), cycle(1, flipped: true), cycle(2, flipped: true)], now: -12, isPlaying: false)
        XCTAssertEqual(preview.notes.map(\.sameHandGap), [12, 12, 12, 6, 6, 12, 12, 12, 12, 12, 12, 12])
        XCTAssertEqual(preview.notes.map(\.stroke.hand).prefix(6), [.right, .left, .right, .left, .left, .right])
    }

    func testATempoChangeAtTheRepeatKeepsTheLastStrokesTime() {
        // A routine step from 60 to 240 BPM: a tick of the cycle before lasted four times as long. Its
        // last L, 6 ticks before the repeat, was played 250 ms ago and must not light up again in the
        // 11.5 ticks a receiver stays lit at the new tempo.
        let faster = frame(passed: cycle(0), passedStretch: 4, cycles: [cycle(1)], now: 2, pressTicks: 11.5)
        XCTAssertEqual(faster.sounding, [.right])
        // From 240 to 60 BPM that L was played 62 ms before the repeat: still lit just after it.
        let slower = frame(passed: cycle(0), passedStretch: 0.25, cycles: [cycle(1)], now: 0.5, pressTicks: 2.88)
        XCTAssertEqual(slower.sounding, [.left, .right])
        // A challenge draws the cycle's notes as far past the line as the time since they were due.
        let stage = frame(passed: cycle(0), passedStretch: 4, cycles: [cycle(1)], now: 1, stage: true)
        XCTAssertEqual(stage.notes.prefix(4).map(\.tick), [-96, -72, -48, -24])
        // The stretch comes from the two tempos: a cycle played at 60 BPM, seen at 240.
        let played = PracticeController.CycleTrail.Played(cycle: cycle(0), bpm: 60)
        XCTAssertEqual(played.stretch(at: 240), 4)
        XCTAssertEqual(played.stretch(at: 60), 1)
        XCTAssertEqual(frame(passed: played.cycle, passedStretch: played.stretch(at: 240), cycles: [cycle(1)], now: 1,
                             stage: true).notes[3].tick, -24)
    }

    func testTheLeadAtTheLineIsTheFirstCyclesDuringTheCountIn() {
        func bar(countIn: Bool, flipped: Bool, cycle: Int = 0) -> BarInfo {
            BarInfo(startSample: 0, samplesPerTick: 1, ticks: 48, patternIndex: 0, generation: 0, flipped: flipped, bpm: 80,
                    isCountIn: countIn, cycle: cycle)
        }
        var snap = PlaybackSnapshot()
        // Counting in with R leading. The player switches to L; the first cycle isn't generated yet.
        snap.bar = bar(countIn: true, flipped: false)
        XCTAssertFalse(snap.leadAtTheLine)
        // Once it is generated with the new lead, that is what arrives at the line.
        snap.upcomingBars = [bar(countIn: false, flipped: true)]
        XCTAssertTrue(snap.leadAtTheLine)
        // While a cycle plays, a bar generated ahead with the other lead doesn't count yet.
        snap.bar = bar(countIn: false, flipped: false)
        snap.upcomingBars = [bar(countIn: false, flipped: true, cycle: 1)]
        XCTAssertFalse(snap.leadAtTheLine)
        snap.flipped = true
        snap.bar = bar(countIn: false, flipped: true, cycle: 1)
        XCTAssertTrue(snap.leadAtTheLine)
    }

    func testAnUnknownNeighborIsTakenToRepeatThePattern() {
        // R L . R in a beat: the hand that ends a cycle starts the next one a sixteenth later.
        let pattern = Rudiment(id: "custom.wrap", number: nil, name: "Wrap", category: .custom, beats: 1,
                               strokes: [Stroke(tick: 0, hand: .right), Stroke(tick: 6, hand: .left), Stroke(tick: 18, hand: .right)])
        let cycles = (0...1).map { Cycle(cycle: $0, rudiment: pattern, flipped: false, isGap: false) }
        // Random mode knows one cycle ahead at most. The last cycle it knows is drawn as if the pattern
        // went on, so its heads keep their shape when it does.
        let alone = frame(cycles: [cycles[0]], now: -12, isPlaying: false)
        let followed = frame(cycles: cycles, now: -12, isPlaying: false)
        XCTAssertEqual(alone.notes.map(\.sameHandGap), [6, 24, 6])
        XCTAssertEqual(Array(followed.notes.map(\.sameHandGap).prefix(3)), [6, 24, 6])
    }

    func testAnEditedPatternDoesNotBorrowTheGapsOfItsOldVersion() {
        // A custom pattern saved while it plays: the cycle before still has the old strokes under the
        // same id. Old: R . . R (21 and 3 ticks apart around the repeat). New: one R per beat.
        let old = Rudiment(id: "custom.edit", number: nil, name: "Edit", category: .custom, beats: 1,
                           strokes: [Stroke(tick: 0, hand: .right), Stroke(tick: 21, hand: .right)])
        let new = Rudiment(id: "custom.edit", number: nil, name: "Edit", category: .custom, beats: 1,
                           strokes: [Stroke(tick: 0, hand: .right)])
        let shown = frame(passed: Cycle(cycle: 0, rudiment: old, flipped: false, isGap: false),
                          cycles: (1...3).map { Cycle(cycle: $0, rudiment: new, flipped: false, isGap: false) },
                          now: -30, isPlaying: false)
        // The first new R is 3 ticks after the old pattern's last one; from then on they are a beat apart.
        XCTAssertEqual(shown.notes.map(\.sameHandGap), [3, 3, 3, 24, 24])
        // The other way round, a stroke was added: the new cycles have more strokes than the old one.
        let grown = frame(passed: Cycle(cycle: 0, rudiment: new, flipped: false, isGap: false),
                          cycles: (1...2).map { Cycle(cycle: $0, rudiment: old, flipped: false, isGap: false) },
                          now: -30, isPlaying: false)
        XCTAssertEqual(grown.notes.map(\.sameHandGap), [24, 21, 3, 3, 3])
    }

    func testTheCycleJustPlayedIsRemembered() {
        var trail = PracticeController.CycleTrail()
        trail.advance(run: 1, to: cycle(0), bpm: 100)
        XCTAssertNil(trail.passed)                       // nothing comes before the first cycle
        trail.advance(run: 1, to: cycle(1), bpm: 120)
        XCTAssertEqual(trail.passed?.cycle.cycle, 0)
        XCTAssertEqual(trail.passed?.bpm, 100)           // at the tempo it was played
        trail.advance(run: 1, to: cycle(1), bpm: 120)    // asked again within the same cycle
        XCTAssertEqual(trail.passed?.cycle.cycle, 0)
        trail.advance(run: 1, to: cycle(4), bpm: 120)    // the highway was away for a few cycles
        XCTAssertNil(trail.passed)
        trail.advance(run: 1, to: cycle(5), bpm: 120)
        XCTAssertEqual(trail.passed?.cycle.cycle, 4)
        trail.advance(run: 2, to: cycle(6), bpm: 120)    // another run, whatever its numbers
        XCTAssertNil(trail.passed)
        trail.advance(run: 2, to: nil, bpm: 120)         // a count-in: no cycle is playing yet
        trail.advance(run: 2, to: cycle(7), bpm: 120)
        XCTAssertNil(trail.passed)
    }
}

final class FlippedReadoutTests: XCTestCase {
    func testStickingReadsAsPlayedWithTheLeadSwitched() throws {
        let paradiddle = try XCTUnwrap(RudimentLibrary.all.first { $0.name == "Single Paradiddle" })
        XCTAssertEqual(paradiddle.stickingText(flipped: false), ">R L R R  >L R L L")
        XCTAssertEqual(paradiddle.stickingText(flipped: true), ">L R L L  >R L R R")
        XCTAssertEqual(paradiddle.stickingText, paradiddle.stickingText(flipped: false))
    }

    func testDragsKeepRoomBeforeTheFirstNoteOfANarrowBeat() {
        // Two grace notes reach about 2.45 staff spaces to the left of the note they lead into.
        let drags = StaffMetrics(space: 8, hasAccents: false, hasTuplets: false, hasDrags: true)
        XCTAssertGreaterThanOrEqual(drags.sidePad(width: 112), 8 * 2.45)
        let plain = StaffMetrics(space: 8, hasAccents: false, hasTuplets: false)
        XCTAssertEqual(plain.sidePad(width: 112), 112 * 0.14, accuracy: 1e-9)
    }
}

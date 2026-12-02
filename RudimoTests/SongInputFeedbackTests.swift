import QuartzCore
import XCTest
@testable import Rudimo
import RudimoAudio

final class SongInputFeedbackTests: XCTestCase {
    @MainActor func testNotesFallTowardReceiversCenteredOverBothPads() {
        for size in [CGSize(width: 360, height: 500), CGSize(width: 760, height: 155), CGSize(width: 802, height: 860)] {
            let field = SongNoteHighway.Field(size: size, beatDuration: 0.55)
            XCTAssertEqual(field.column(.left), size.width / 4)
            XCTAssertEqual(field.column(.right), size.width * 3 / 4)
            XCTAssertEqual(field.y(field.beatDuration * field.visibleBeats), 0, accuracy: 1e-8)
            XCTAssertLessThan(field.y(0.4), field.y(0.2))
            XCTAssertLessThan(field.y(0.2), field.targetY)
            XCTAssertEqual(field.impactY(0), field.targetY)
            XCTAssertGreaterThan(field.impactY(-0.12), field.targetY)
            XCTAssertLessThan(field.impactY(-0.12), size.height)
        }
    }

    @MainActor func testFallingSixteenthsHaveLargeHeadsAndRoomBetweenOnsets() {
        // Minimum distances in points for a portrait phone, a short landscape lane and an iPad.
        let layouts: [(size: CGSize, head: CGFloat, sixteenth: CGFloat)] = [
            (CGSize(width: 360, height: 500), 60, 72),
            (CGSize(width: 760, height: 155), 28, 34),
            (CGSize(width: 802, height: 860), 83, 99)
        ]
        for layout in layouts {
            for bpm in [78.0, 131.0] {
                let beat = 60 / bpm
                let field = SongNoteHighway.Field(size: layout.size, beatDuration: beat)
                let spacing = field.y(0) - field.y(beat / 4)
                XCTAssertGreaterThanOrEqual(field.side, layout.head)
                XCTAssertGreaterThanOrEqual(spacing, layout.sixteenth)
                XCTAssertLessThan(field.side, spacing)
                XCTAssertGreaterThanOrEqual(field.receiverSide, field.side)
                XCTAssertLessThanOrEqual(field.targetY + field.receiverSide / 2 + 2, layout.size.height)
            }
        }
    }

    @MainActor func testOrnamentsClearTheBeatRulerInNarrowSongLanes() {
        let field = SongNoteHighway.Field(size: CGSize(width: 280, height: 960), beatDuration: 0.5)
        let gutterLeft = (field.size.width - field.gutter) / 2
        let gutterRight = (field.size.width + field.gutter) / 2
        XCTAssertGreaterThan(field.side, 75)
        XCTAssertGreaterThan(field.ornamentReach, 8)
        XCTAssertLessThanOrEqual(field.column(.left) + field.side / 2 + 3 + field.ornamentReach, gutterLeft)
        XCTAssertGreaterThanOrEqual(field.column(.right) - field.side / 2 - field.ornamentReach, gutterRight)
    }

    @MainActor func testRapidStrokesInOneLaneRemainSeparate() throws {
        let field = SongNoteHighway.Field(size: CGSize(width: 380, height: 500), beatDuration: 0.6)
        let first = try XCTUnwrap(SongChart(take: .firstCount).notes.first)
        func note(_ ms: Int, opposite: Bool = false) -> SongChart.Note {
            var stroke = first.stroke
            if opposite { stroke.hand = stroke.hand.flipped }
            return SongChart.Note(millisecond: ms, stroke: stroke, rudiment: first.rudiment, strokeCount: first.strokeCount)
        }
        let notes = [note(100), note(125, opposite: true), note(150), note(600)]
        let separation = field.y(0.10) - field.y(0.15)
        for index in [0, 2] {
            let height = field.noteHeight(at: index, in: notes)
            XCTAssertGreaterThanOrEqual(height, 14)
            XCTAssertGreaterThanOrEqual(separation - height, 9)
        }
        XCTAssertEqual(field.noteHeight(at: 1, in: notes), field.side)
        XCTAssertEqual(field.noteHeight(at: 3, in: notes), field.side)
    }

    func testRulerFollowsRecordedBeatsThroughRestsAndStopsAtTheFreeEnding() throws {
        for take in SongTake.allCases {
            let chart = try SongChart(take: take)
            XCTAssertNil(chart.beatMark(-5))
            for index in -4..<0 {
                let click = try XCTUnwrap(chart.beatMark(index))
                XCTAssertEqual(click.number, -index)
                XCTAssertEqual(chart.beat(at: click.time), Double(index), accuracy: 1e-8)
            }
            for (index, ms) in chart.beatMilliseconds.enumerated() {
                let mark = try XCTUnwrap(chart.beatMark(index))
                XCTAssertEqual(mark.time, Double(ms) / 1000)
                XCTAssertEqual(mark.number, index % chart.beatsPerBar + 1)
                XCTAssertEqual(mark.isDownbeat, index.isMultiple(of: chart.beatsPerBar))
                XCTAssertEqual(chart.beat(at: mark.time), Double(index), accuracy: 1e-8)
            }
            XCTAssertNil(chart.beatMark(chart.beatMilliseconds.count))
        }
    }

    @MainActor func testStrikesKeepEachPressedHandAndJudgedNoteUntilTheEffectEnds() throws {
        let game = SongPerformance()
        defer { game.leave() }
        game.start(.firstCount, offsetMs: 60)
        let chart = try XCTUnwrap(game.chart)
        let now = CACurrentMediaTime()
        game.update(at: now)
        let zero = now - game.elapsed
        let first = chart.notes[0]
        let onBeat = Double(first.millisecond) / 1000
        // Muted taps still have a visible response. A second tap cannot erase the matched note.
        game.tap(first.stroke.hand, at: zero + onBeat + 0.06, sound: false)
        game.tap(first.stroke.hand.flipped, at: zero + onBeat + 0.10, sound: false)
        XCTAssertEqual(game.recentStrikes.map(\.hand), [first.stroke.hand, first.stroke.hand.flipped])
        XCTAssertEqual(game.recentStrikes.first?.judgment?.grade, .perfect)
        XCTAssertEqual(game.recentStrikes.first?.judgment?.note.strokeIndex, 0)
        XCTAssertEqual(try XCTUnwrap(game.recentStrikes.first?.time), onBeat + 0.06, accuracy: 0.006)
        XCTAssertNil(game.recentStrikes.last?.judgment)
        game.update(at: zero + onBeat + 0.10 + SongPerformance.Strike.lifetime + 0.04)
        XCTAssertTrue(game.recentStrikes.isEmpty)
        let second = chart.notes[1]
        game.tap(second.stroke.hand.flipped, at: zero + Double(second.millisecond) / 1000 + 0.06, sound: false)
        let wrong = try XCTUnwrap(game.recentStrikes.last)
        XCTAssertEqual(wrong.hand, second.stroke.hand.flipped)
        XCTAssertEqual(wrong.judgment?.note.hand, second.stroke.hand)
        XCTAssertEqual(wrong.judgment?.grade, .wrongHand)
        game.leave()
        XCTAssertTrue(game.recentStrikes.isEmpty)
    }

    @MainActor func testImpactLocationUsesCalibratedTimingForBothOffsetDirections() throws {
        let game = SongPerformance()
        defer { game.leave() }
        for offsetMs in [-180.0, 180.0] {
            game.start(.firstCount, offsetMs: offsetMs)
            let chart = try XCTUnwrap(game.chart)
            let now = CACurrentMediaTime()
            game.update(at: now)
            let zero = now - game.elapsed
            for (note, earlyBy) in zip(chart.notes, [0.0, 0.050, -0.040]) {
                let press = Double(note.millisecond) / 1000 + offsetMs / 1000 - earlyBy
                game.tap(note.stroke.hand, at: zero + press, sound: false)
                let impact = try XCTUnwrap(game.recentStrikes.last)
                XCTAssertNotNil(impact.judgment)
                XCTAssertEqual(impact.secondsToNote, earlyBy, accuracy: 0.006)
                XCTAssertEqual(impact.time, press, accuracy: 0.006)
            }
        }
    }

    @MainActor func testANoteIsKeptForTheHighwayWhileItCanStillBeHit() throws {
        let game = SongPerformance()
        defer { game.leave() }
        // A hit is judged 180 ms earlier than it lands: a note can be hit until 310 ms after its time.
        game.start(.firstCount, offsetMs: 180)
        XCTAssertEqual(game.lateHitSeconds, 0.31, accuracy: 1e-9)
        let chart = try XCTUnwrap(game.chart)
        let now = CACurrentMediaTime()
        game.update(at: now)
        let zero = now - game.elapsed
        let first = Double(chart.notes[0].millisecond) / 1000
        // Well inside the window, and well after it: the song's clock is read anew on every update.
        game.update(at: zero + first + 0.25)
        XCTAssertEqual(game.score.pending.first?.strokeIndex, 0)
        XCTAssertEqual(game.firstVisible, 0, "a note the scorer still waits for is still drawn")
        game.update(at: zero + first + 0.40)
        XCTAssertEqual(game.score.pending.first?.strokeIndex, 1)
        XCTAssertEqual(game.firstVisible, 1)
        // Hits judged later than they land close the window sooner; it never opens before the note.
        game.start(.firstCount, offsetMs: -60)
        XCTAssertEqual(game.lateHitSeconds, 0.07, accuracy: 1e-9)
        game.start(.firstCount, offsetMs: -180)
        XCTAssertEqual(game.lateHitSeconds, 0)
    }

    @MainActor func testTheHighwayLearnsHowLongAChallengeNoteCanStillBeHit() {
        let controller = PracticeController(library: UserLibrary(fileURL: nil))
        let settings = controller.settings
        defer { controller.stop(); controller.settings = settings }
        controller.settings.challengeInput = .touch
        controller.settings.inputOffsetMs = 40
        controller.settings.micOffsetMs = 90
        // In practice a note is gone as it reaches the line.
        XCTAssertEqual(controller.lateHitSeconds, 0)
        controller.startChallenge()
        XCTAssertEqual(controller.gameMode, .challenge)
        // The scorer's 130 ms, and a pad hit is judged 40 ms earlier than it lands.
        XCTAssertEqual(controller.lateHitSeconds, 0.17, accuracy: 1e-9)
        controller.settings.inputOffsetMs = -200
        XCTAssertEqual(controller.lateHitSeconds, 0)
        controller.stop()
        XCTAssertEqual(controller.lateHitSeconds, 0)
    }

    func testANoteCloserToItsTimeIsDrawnOverALaterOne() throws {
        let chart = try SongChart(take: .first)
        let field = SongNoteHighway.Field(size: CGSize(width: 700, height: 900), beatDuration: chart.initialBeatDuration)
        // Just after the eleventh note; the thirteenth has been played.
        let elapsed = Double(chart.notes[10].millisecond) / 1000 + 0.05
        let order = SongNoteHighway.drawOrder(notes: chart.notes, firstVisible: 9, elapsed: elapsed, field: field, played: [12])
        XCTAssertGreaterThanOrEqual(order.count, 4)
        XCTAssertEqual(order.last, 9, "the note longest past its time is drawn last, over the others")
        XCTAssertEqual(order, order.sorted(by: >))
        XCTAssertFalse(order.contains(12))
        // The list ends at the top edge.
        let topmost = try XCTUnwrap(order.first)
        XCTAssertLessThan(field.y(Double(chart.notes[topmost + 1].millisecond) / 1000 - elapsed), -field.side)
        XCTAssertGreaterThanOrEqual(field.y(Double(chart.notes[topmost].millisecond) / 1000 - elapsed), -field.side)
    }

    @MainActor func testATempoAskedForWhilePlayingIsNotTakenBack() async throws {
        let controller = PracticeController(library: UserLibrary(fileURL: nil))
        let settings = controller.settings
        defer { controller.stop(); controller.settings = settings }
        controller.settings.countInBeats = 0
        controller.settings.accel.enabled = false
        controller.settings.autoFlipEvery = 0
        controller.settings.random.enabled = false
        controller.bpm = 120
        controller.play()
        XCTAssertTrue(controller.isPlaying)
        let deadline = Date().addingTimeInterval(5)
        while controller.playback.bar == nil, Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertNotNil(controller.playback.bar, "nothing was heard")
        // One step every 50 ms for three seconds, across several bars. Each bar was generated a moment
        // before it is heard, with an older tempo: hearing it must not take a newer one back.
        var takenBack: [Int] = []
        for step in 1...60 {
            controller.bpm = 120 + step
            try await Task.sleep(for: .milliseconds(50))
            if controller.bpm != 120 + step { takenBack.append(controller.bpm) }
        }
        XCTAssertEqual(takenBack, [])
        // The last bars made before the last request play out.
        try await Task.sleep(for: .milliseconds(1200))
        XCTAssertEqual(controller.bpm, 180)
        XCTAssertEqual(controller.playback.bpm, 180)
    }

    @MainActor func testCalibrationLeavesTheTempoThePlayerChose() async throws {
        let controller = PracticeController(library: UserLibrary(fileURL: nil))
        let settings = controller.settings
        defer { controller.stop(); controller.settings = settings }
        controller.bpm = 132
        controller.startCalibration(input: .touch)
        XCTAssertTrue(controller.isPlaying)
        // The calibration clicks at a tempo of its own. Wait for its count-in and the first click.
        let deadline = Date().addingTimeInterval(8)
        while controller.playback.bar?.isCountIn != false, Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(controller.playback.bar?.isCountIn, false, "the clicks were never heard")
        XCTAssertEqual(controller.playback.bpm, Double(PracticeController.calibrationBPM))
        try await Task.sleep(for: .milliseconds(300))
        // The sequencer plays what it was asked for, so there is nothing of its own to take over.
        XCTAssertEqual(controller.bpm, 132)
    }

    @MainActor func testStageCanCalibrateTouchWhileTheChallengeUsesMicrophone() {
        let controller = PracticeController(library: UserLibrary(fileURL: nil))
        let settings = controller.settings
        defer { controller.stop(); controller.settings = settings }
        controller.settings.challengeInput = .microphone
        controller.settings.micOffsetMs = -55
        controller.settings.inputOffsetMs = 35
        controller.startCalibration(input: .touch)
        XCTAssertEqual(controller.gameMode, .calibration)
        XCTAssertEqual(controller.hud.input, .touch)
        XCTAssertTrue(controller.isPlaying)
        controller.stop()
        XCTAssertEqual(controller.settings.challengeInput, .microphone)
        XCTAssertEqual(controller.settings.micOffsetMs, -55)
        XCTAssertEqual(controller.settings.inputOffsetMs, 35)
    }
}

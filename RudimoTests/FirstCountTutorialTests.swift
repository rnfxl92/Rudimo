import AVFAudio
import Observation
import QuartzCore
import XCTest
@testable import Rudimo
import RudimoAudio

final class FirstCountTutorialTests: XCTestCase {
    func testRecordedLessonsGiveThePlayerTimeToListenAndPreviewEachSticking() throws {
        let take = SongTake.firstCount
        let file = try AVAudioFile(forReading: take.resource("mp3"))
        XCTAssertEqual(Double(file.length) / file.processingFormat.sampleRate, take.duration, accuracy: 0.03)
        let chart = try SongChart(take: take)
        let first = try XCTUnwrap(chart.notes.first)
        let last = try XCTUnwrap(chart.notes.last)
        XCTAssertGreaterThan(Double(first.millisecond) / 1000 - chart.firstBeat, 3.5 * chart.initialBeatDuration)
        XCTAssertEqual(FirstCountTutorial.cue(at: -1, nextNote: 0, in: chart), .countIn)
        XCTAssertEqual(FirstCountTutorial.cue(at: chart.firstBeat, nextNote: 0, in: chart), .listen)
        XCTAssertEqual(FirstCountTutorial.cue(at: take.duration, nextNote: chart.notes.count, in: chart), .ending)
        XCTAssertLessThan(Double(last.millisecond) / 1000, take.duration)
        let stickings = ["RL", "RRLL", "RLRRLRLL"]
        var start = 0
        for (lesson, sticking) in zip(FirstCountTutorial.Lesson.allCases, stickings) {
            let phrase = chart.notes[start...].prefix { $0.rudiment.number == lesson.rawValue }
            let entrance = try XCTUnwrap(phrase.first)
            XCTAssertEqual(phrase.prefix(sticking.count).map(\.stroke.hand.rawValue).joined(), sticking)
            let cueTime = Double(entrance.millisecond) / 1000 - chart.initialBeatDuration * 0.5
            XCTAssertEqual(FirstCountTutorial.cue(at: cueTime, nextNote: start, in: chart), .play(lesson))
            start += phrase.count
        }
        XCTAssertEqual(start, chart.notes.count)
    }

    func testRestBarsPromptForSilenceAndPreviewTheReturningParadiddle() throws {
        let chart = try SongChart(take: .firstCount)
        let rests = chart.restMilliseconds.dropFirst() // The opening bar has its own listening cue.
        XCTAssertEqual(rests.count, 2)
        for rest in rests {
            let index = try XCTUnwrap(chart.notes.firstIndex { $0.millisecond >= rest.upperBound })
            let middle = Double(rest.lowerBound + rest.upperBound) / 2000
            XCTAssertEqual(FirstCountTutorial.cue(at: middle, nextNote: index, in: chart), .rest)
            let pickup = Double(rest.upperBound) / 1000 - chart.initialBeatDuration * 0.5
            XCTAssertEqual(FirstCountTutorial.cue(at: pickup, nextNote: index, in: chart), .play(.paradiddle))
        }
    }

    @MainActor func testAudioStopExplainsTheReturnToSongSelection() async {
        let center = NotificationCenter()
        let game = SongPerformance(notificationCenter: center)
        defer { game.leave() }
        game.openTutorial(sound: false)
        game.stopForAudioIssue(.outputChanged)
        XCTAssertEqual(game.phase, .padPractice)
        game.openTutorial(sound: true)
        let stopped = expectation(description: "Background route changes update the stage on the main thread")
        withObservationTracking {
            _ = game.phase
        } onChange: {
            XCTAssertTrue(Thread.isMainThread)
            stopped.fulfill()
        }
        DispatchQueue.global().async {
            center.post(name: AVAudioSession.routeChangeNotification, object: nil,
                        userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
        }
        await fulfillment(of: [stopped], timeout: 3)
        XCTAssertEqual(game.phase, .selection)
        XCTAssertEqual(game.errorMessage, SongPerformance.AudioStop.outputChanged.message)
        game.start(.firstCount, offsetMs: 0)
        XCTAssertNil(game.errorMessage)
        game.stopForAudioIssue(.interruption)
        XCTAssertEqual(game.phase, .selection)
        XCTAssertEqual(game.errorMessage, SongPerformance.AudioStop.interruption.message)
    }

    @MainActor func testWarmupWrongHandMusicResultsAndReplay() throws {
        let game = SongPerformance()
        defer { game.leave() }
        game.openTutorial(sound: true)
        XCTAssertNil(game.errorMessage)
        XCTAssertEqual(game.phase, .padPractice)
        game.practicePad(.right)
        XCTAssertEqual(game.padStep, .left)
        game.practicePad(.left)
        game.practicePad(.left)
        XCTAssertEqual(game.padStep, .right)
        game.practicePad(.right)
        XCTAssertEqual(game.padStep, .ready)
        XCTAssertEqual(game.score.judged, 0)
        game.start(.firstCount, offsetMs: 0)
        let chart = try XCTUnwrap(game.chart)
        let now = CACurrentMediaTime()
        game.update(at: now)
        let zero = now - game.elapsed
        game.tap(.left, at: zero + chart.firstBeat, sound: false)
        XCTAssertEqual(game.score.penalizedStrays, 0)
        for (index, note) in chart.notes.enumerated() {
            let time = zero + Double(note.millisecond) / 1000
            game.update(at: time)
            if index == 0 {
                game.tap(note.stroke.hand.flipped, at: time, sound: false)
            } else if index != 1 {
                game.tap(note.stroke.hand, at: time, sound: false)
            }
        }
        game.update(at: zero + game.duration + 0.5)
        XCTAssertEqual(game.phase, .result)
        let results = FirstCountTutorial.results(chart: chart, score: game.score)
        XCTAssertEqual(results.map(\.lesson), [.alternating, .doubles, .paradiddle])
        XCTAssertEqual(results.map(\.total).reduce(0, +), chart.notes.count)
        XCTAssertEqual(results.map(\.correct), [results[0].total - 2, results[1].total, results[2].total])
        game.start(.firstCount, offsetMs: 0)
        XCTAssertEqual(game.phase, .playing)
        XCTAssertEqual(game.score.judged, 0)
        game.openTutorial(sound: false)
        XCTAssertEqual(game.padStep, .left)
        game.leave()
        XCTAssertEqual(game.phase, .selection)
    }
}

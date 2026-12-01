import AVFAudio
import QuartzCore
import XCTest
@testable import Rudimo
import RudimoAudio

final class SongStageTests: XCTestCase {
    func testSelectionTempoUsesTheMeasuredPulsesOfEachRecording() async throws {
        let tempos = await SongChart.averageBPMs.value
        XCTAssertEqual(Set(tempos.keys), Set(SongTake.allCases))
        XCTAssertEqual(tempos[.firstCount], 78)
        XCTAssertEqual(tempos[StageSong.backbeatSteps.first], 96)
        XCTAssertEqual(tempos[StageSong.backbeatSteps.second], 97)
        XCTAssertEqual(tempos[.first], 92)
        XCTAssertEqual(tempos[.second], 94)
        for take in SongTake.allCases {
            let beats = try SongChart(take: take).beatMilliseconds
            let measuredMinutes = Double(beats[beats.count - 1] - beats[0]) / 60_000
            XCTAssertEqual(tempos[take], Int((Double(beats.count - 1) / measuredMinutes).rounded()), take.id)
        }
    }

    func testLiveTempoFollowsTheCountInAndChangesOnlyOnBarLines() throws {
        for take in SongTake.allCases {
            let chart = try SongChart(take: take)
            let beats = chart.beatMilliseconds
            let meter = chart.beatsPerBar
            let openingBPM = Int((60 / chart.initialBeatDuration).rounded())
            XCTAssertEqual(chart.bpm(at: chart.firstBeat - 4 * chart.initialBeatDuration), openingBPM, take.id)
            var finalBPM = openingBPM
            for start in stride(from: 0, to: beats.count - 1, by: meter) {
                let startTime = Double(beats[start]) / 1000
                let endTime = Double(beats[start + meter]) / 1000
                let bpm = Int((60_000 * Double(meter) / Double(beats[start + meter] - beats[start])).rounded())
                XCTAssertEqual(chart.bpm(at: startTime), bpm, take.id)
                XCTAssertEqual(chart.bpm(at: (startTime + endTime) / 2), bpm, take.id)
                XCTAssertEqual(chart.bpm(at: endTime - 0.0001), bpm, take.id)
                finalBPM = bpm
            }
            XCTAssertEqual(chart.bpm(at: Double(beats[beats.count - 1]) / 1000), finalBPM, take.id)
            XCTAssertEqual(chart.bpm(at: take.duration), finalBPM, take.id)
        }
    }

    func testCatalogHasTwoDistinctPlayableRecordingsPerSong() throws {
        XCTAssertEqual(StageSong.all.count, 8)
        XCTAssertEqual(SongTake.allCases.count, 17)
        XCTAssertEqual(Set(SongTake.allCases), Set([.firstCount] + StageSong.all.flatMap(\.takes)))
        XCTAssertEqual(Set(SongTake.allCases.map(\.id)).count, 17)
        for song in StageSong.all {
            XCTAssertEqual(song.takes.map(\.number), [1, 2])
            let first = try SongChart(take: song.first)
            let second = try SongChart(take: song.second)
            XCTAssertNotEqual(first.beatMilliseconds, second.beatMilliseconds, song.title)
            for (take, chart) in zip(song.takes, [first, second]) {
                let audio = try AVAudioFile(forReading: take.resource("mp3"))
                let duration = Double(audio.length) / audio.processingFormat.sampleRate
                XCTAssertEqual(duration, take.duration, accuracy: 0.03, take.id)
                XCTAssertEqual(chart.beat(at: chart.firstBeat - 4 * chart.initialBeatDuration), -4, accuracy: 0.001)
                let anchor = chart.beatMilliseconds.count / 2
                XCTAssertEqual(chart.beat(at: Double(chart.beatMilliseconds[anchor]) / 1000), Double(anchor), accuracy: 0.001)
                XCTAssertGreaterThan(chart.notes.count, 32, take.id)
                let last = try XCTUnwrap(chart.notes.last)
                XCTAssertLessThan(Double(last.millisecond) / 1000, duration, take.id)
                XCTAssertTrue(zip(chart.notes, chart.notes.dropFirst()).allSatisfy { $0.millisecond < $1.millisecond }, take.id)
                XCTAssertEqual(Set(chart.notes.map(\.stroke.hand)), [.left, .right], take.id)
                XCTAssertTrue(chart.notes.allSatisfy { note in
                    note.rudiment.strokes.prefix(note.strokeCount).contains { $0.tick == note.stroke.tick }
                }, take.id)

                var keeper = ScoreKeeper(sampleRate: 1000)
                let notes = chart.expectedNotes()
                keeper.add(notes)
                for note in notes {
                    XCTAssertEqual(keeper.tap(hand: note.hand, at: Double(note.time))?.grade, .perfect, take.id)
                }
                XCTAssertEqual(keeper.judged, notes.count, take.id)
                XCTAssertEqual(keeper.accuracy, 1, take.id)
            }
        }
    }

    func testOriginalParadiddleHookAndFiveStrokeTransition() throws {
        for take in StageSong.snareParadiddle.takes {
            let chart = try SongChart(take: take)
            XCTAssertEqual(chart.notes.first?.millisecond, take == .first ? 110 : 185)
            XCTAssertEqual(chart.notes.last?.millisecond, take == .first ? 194_333 : 212_522)
            XCTAssertTrue(chart.notes.last?.stroke.accent == true)
            let hook = chart.notes.drop(while: { $0.pattern != "Single Paradiddle" }).prefix(8)
            XCTAssertEqual(hook.map(\.stroke.hand.rawValue).joined(), "RLRRLRLL")
            let flam = chart.notes.filter { $0.pattern == "Flam Accent" }
            XCTAssertTrue(flam.contains { $0.stroke.ornament == .flam })
            let roll = chart.notes.filter { $0.pattern == "Five Stroke Roll" }
            XCTAssertEqual(roll.map(\.stroke.hand.rawValue).joined(), "RRLLR")
            XCTAssertTrue(roll.allSatisfy { $0.strokeCount == 5 })
            XCTAssertTrue(roll.last?.stroke.accent == true)
        }
    }

    @MainActor func testCalibratedLastHitCanBeJudgedAfterTheRecordingEnds() throws {
        let take = try XCTUnwrap(StageSong.all.first { $0.id == "roll-circuit" }?.second)
        let game = SongPerformance()
        defer { game.leave() }
        game.start(take, offsetMs: 180)
        let chart = try XCTUnwrap(game.chart)
        let last = try XCTUnwrap(chart.notes.last)
        let now = CACurrentMediaTime()
        game.update(at: now)
        let zero = now - game.elapsed
        let tapTime = Double(last.millisecond) / 1000 + 0.18
        XCTAssertGreaterThan(tapTime, game.duration)
        game.update(at: zero + game.duration + 0.01)
        XCTAssertEqual(game.phase, .playing)
        game.tap(last.stroke.hand, at: zero + tapTime, sound: false)
        XCTAssertEqual(game.lastGrade, .perfect)
        game.update(at: zero + tapTime + game.score.windows.ok + 0.02)
        XCTAssertEqual(game.phase, .result)
        XCTAssertEqual(game.score.counts[.perfect], 1)
    }

    @MainActor func testCountInInputScoringFinishAndReplay() throws {
        let game = SongPerformance()
        defer { game.leave() }
        for take in SongTake.allCases {
            game.start(take, offsetMs: 40)
            XCTAssertNil(game.errorMessage)
            XCTAssertEqual(game.phase, .playing)
            let chart = try XCTUnwrap(game.chart)
            let now = CACurrentMediaTime()
            game.update(at: now)
            XCTAssertLessThan(game.elapsed, 0)
            let zero = now - game.elapsed
            game.tap(.left, at: now, sound: false)
            XCTAssertEqual(game.score.penalizedStrays, 0)
            let first = chart.notes[0]
            game.tap(first.stroke.hand, at: zero + Double(first.millisecond) / 1000 + 0.04, sound: true)
            XCTAssertEqual(game.lastGrade, .perfect)
            XCTAssertEqual(game.score.combo, 1)
            let second = chart.notes[1]
            game.tap(second.stroke.hand, at: zero + Double(second.millisecond) / 1000 + 0.04, sound: false)
            let third = chart.notes[2]
            let testWrongHand = take == .first || take == .second
            game.tap(testWrongHand ? third.stroke.hand.flipped : third.stroke.hand,
                     at: zero + Double(third.millisecond) / 1000 + 0.04, sound: false)
            XCTAssertEqual(game.lastGrade, testWrongHand ? .wrongHand : .perfect, take.id)
            game.update(at: zero + game.duration + 0.5)
            XCTAssertEqual(game.phase, .result)
            XCTAssertEqual(game.score.judged, chart.notes.count)
            XCTAssertEqual(game.score.counts[.miss], chart.notes.count - 3)
            game.start(take, offsetMs: 0)
            XCTAssertEqual(game.phase, .playing)
            XCTAssertEqual(game.score.judged, 0)
            game.leave()
            XCTAssertEqual(game.phase, .selection)
            XCTAssertNil(game.chart)
        }
    }
}

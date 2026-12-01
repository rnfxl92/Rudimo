import Foundation
import QuartzCore
import XCTest
@testable import Rudimo

final class SongRecordTests: XCTestCase {
    private func temporaryLibraryURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("userdata.json")
    }

    @MainActor func testOldLibrariesKeepTheirDataAndTakeBestsSurviveRelaunch() throws {
        let url = try temporaryLibraryURL()
        try Data(#"{"xp":42,"dailySeconds":{"2026-01-01":120}}"#.utf8).write(to: url)
        let library = UserLibrary(fileURL: url)
        XCTAssertNil(library.songBest(for: .first))
        library.recordSong(.first, score: 2_500, accuracy: 0.91)
        library.recordSong(.first, score: 2_000, accuracy: 0.98)
        library.recordSong(.first, score: 3_000, accuracy: 0.81)
        library.recordSong(.first, score: 3_000, accuracy: 0.75)
        library.recordSong(.second, score: 300, accuracy: 0.66)
        library.recordSong(.firstCount, score: 0, accuracy: 0)
        library.waitForPendingWrites()

        let loaded = UserLibrary(fileURL: url)
        XCTAssertEqual(loaded.xp, 42)
        XCTAssertEqual(loaded.totalSeconds, 120)
        XCTAssertEqual(loaded.challengesPlayed, 0)
        XCTAssertEqual(loaded.songBest(for: .first)?.score, 3_000)
        XCTAssertEqual(loaded.songBest(for: .first)?.accuracy, 0.98)
        XCTAssertEqual(loaded.songBest(for: .first)?.rank, .s)
        XCTAssertEqual(loaded.songBest(for: .second)?.score, 300)
        XCTAssertEqual(loaded.songBest(for: .second)?.rank, .c)
        XCTAssertEqual(loaded.songBest(for: .firstCount)?.rank, .d)
        XCTAssertNil(loaded.songBest(for: StageSong.backbeatSteps.first))
    }

    @MainActor func testMalformedAndObsoleteRecordsDoNotReplaceOtherTakes() throws {
        let url = try temporaryLibraryURL()
        let valid = ["score": 700, "accuracy": 0.83, "scoringVersion": ScoreKeeper.scoringVersion] as [String: Any]
        let obsolete = ["score": 9_900, "accuracy": 1.0, "scoringVersion": ScoreKeeper.scoringVersion - 1] as [String: Any]
        let songs: [String: Any] = [SongTake.first.id: obsolete, SongTake.second.id: valid, SongTake.firstCount.id: "broken"]
        try JSONSerialization.data(withJSONObject: ["songBests": songs]).write(to: url)
        let library = UserLibrary(fileURL: url)
        XCTAssertNil(library.songBest(for: .firstCount))
        XCTAssertNil(library.songBest(for: .first))
        library.recordSong(.first, score: 100, accuracy: 0.7)
        library.waitForPendingWrites()
        let loaded = UserLibrary(fileURL: url)
        XCTAssertEqual(loaded.songBest(for: .first)?.score, 100)
        XCTAssertEqual(loaded.songBest(for: .first)?.rank, .c)
        XCTAssertEqual(loaded.songBest(for: .second)?.score, 700)
        XCTAssertEqual(loaded.songBest(for: .second)?.rank, .b)
    }

    @MainActor func testOnlyCompletedMusicRecordsTheFinalCalibratedScoreOnce() throws {
        let library = UserLibrary(fileURL: nil)
        var finished: [SongTake] = []
        let game = SongPerformance { take, score, accuracy in
            finished.append(take)
            library.recordSong(take, score: score, accuracy: accuracy)
        }
        defer { game.leave() }
        game.openTutorial(sound: false)
        game.practicePad(.left)
        game.leave()
        game.start(.firstCount, offsetMs: 0)
        game.stopForAudioIssue(.interruption)
        game.start(.first, offsetMs: 0)
        game.leave()
        XCTAssertTrue(finished.isEmpty)
        XCTAssertNil(library.songBest(for: .firstCount))
        XCTAssertNil(library.songBest(for: .first))

        let song = try XCTUnwrap(StageSong.all.first { $0.id == "roll-circuit" })
        let take = song.second
        game.start(take, offsetMs: 180)
        let last = try XCTUnwrap(game.chart?.notes.last)
        let now = CACurrentMediaTime()
        game.update(at: now)
        let zero = now - game.elapsed
        let lastTap = Double(last.millisecond) / 1000 + 0.18
        game.update(at: zero + game.duration + 0.01)
        XCTAssertTrue(finished.isEmpty)
        game.tap(last.stroke.hand, at: zero + lastTap, sound: false)
        game.update(at: zero + lastTap + 0.2)
        game.update(at: zero + lastTap + 1)
        XCTAssertEqual(finished, [take])
        XCTAssertEqual(library.songBest(for: take)?.score, 100)
        XCTAssertEqual(library.songBest(for: take)?.accuracy, game.score.accuracy)
    }

    func testRegularSongDifficultiesCoverTheCatalog() {
        let groups = Dictionary(grouping: StageSong.all, by: \.difficulty)
        XCTAssertEqual(Set(groups[.beginner, default: []].map(\.id)), ["backbeat-steps"])
        XCTAssertEqual(Set(groups[.intermediate, default: []].map(\.id)),
                       ["snare-paradiddle", "pocket-diddle", "flam-parade", "clave-diddle", "neon-shuffle"])
        XCTAssertEqual(Set(groups[.advanced, default: []].map(\.id)), ["roll-circuit", "sevenfold-drive"])
    }
}

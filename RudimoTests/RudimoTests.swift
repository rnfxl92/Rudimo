import os
import XCTest
#if canImport(Rudimo)
@testable import Rudimo
#endif
@testable import RudimoAudio

final class RudimentLibraryTests: XCTestCase {
    func testLibraryContainsAll40PASRudiments() {
        let numbers = RudimentLibrary.all.compactMap(\.number)
        XCTAssertEqual(numbers, Array(1...40))
    }

    func testAccentDrillsMoveTheAccent() throws {
        func accents(_ name: String) throws -> [Int] {
            let rudiment = try XCTUnwrap(RudimentLibrary.all.first { $0.name == name }, name)
            return rudiment.strokes.indices.filter { rudiment.strokes[$0].accent }
        }
        XCTAssertEqual(try accents("Double Accents 1-4 (16ths)"), [0, 3, 4, 7])
        XCTAssertEqual(try accents("Double Accents 2-3 (Triplets)"), [1, 2, 4, 5])
        XCTAssertEqual(try accents("Accent on a (Triplets)"), [2, 5])
        // Strict alternation, so the accents move between hands.
        let drill = try XCTUnwrap(RudimentLibrary.all.first { $0.name == "Double Accents 1-3 (Triplets)" })
        XCTAssertEqual(drill.stickingText, ">R L >R  >L R >L")
    }

    func testAdjacentRudimentWraps() {
        let ids = ["a", "b", "c"]
        XCTAssertEqual(PracticeController.adjacentID(in: ids, from: "c", offset: 1), "a")
        XCTAssertEqual(PracticeController.adjacentID(in: ids, from: "a", offset: -1), "c")
        XCTAssertEqual(PracticeController.adjacentID(in: ids, from: nil, offset: 1), "a")
        XCTAssertEqual(PracticeController.adjacentID(in: ids, from: nil, offset: -1), "c")
        XCTAssertNil(PracticeController.adjacentID(in: [], from: "a", offset: 1))
    }

    func testPracticeTimeTints() {
        XCTAssertEqual(PracticeTimeBadge.tint(for: 30), .gray)
        XCTAssertEqual(PracticeTimeBadge.tint(for: 5 * 60), .green)
        XCTAssertEqual(PracticeTimeBadge.tint(for: 20 * 60), .yellow)
        XCTAssertEqual(PracticeTimeBadge.tint(for: 45 * 60), .orange)
        XCTAssertEqual(PracticeTimeBadge.tint(for: 3 * 3600), .red)
    }

    func testPracticeTimeBadgeShowsOneRoundedDownUnit() {
        let ko = Locale(identifier: "ko")
        XCTAssertEqual(PracticeTimeBadge.compactTitle(for: 45, locale: ko), "45초")
        XCTAssertEqual(PracticeTimeBadge.compactTitle(for: 34 * 60 + 50, locale: ko), "34분")
        XCTAssertEqual(PracticeTimeBadge.compactTitle(for: 95 * 60 + 59, locale: ko), "1시간")
        XCTAssertEqual(PracticeTimeBadge.compactTitle(for: 9 * 3600 + 7 * 60, locale: Locale(identifier: "en")), "9h")
    }

    func testIdsAreUnique() {
        let ids = RudimentLibrary.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testStrokesAreSortedAndInsideCycle() {
        for rudiment in RudimentLibrary.all {
            let ticks = rudiment.strokes.map(\.tick)
            XCTAssertEqual(ticks, ticks.sorted(), rudiment.name)
            XCTAssertTrue(ticks.allSatisfy { $0 >= 0 && $0 < rudiment.totalTicks }, rudiment.name)
            XCTAssertFalse(rudiment.strokes.isEmpty, rudiment.name)
        }
    }

    func testParadiddleSticking() throws {
        let paradiddle = try XCTUnwrap(RudimentLibrary.all.first { $0.number == 16 })
        XCTAssertEqual(paradiddle.stickingText, ">R L R R  >L R L L")
    }

    func testParserHandlesOrnamentsAndDurations() throws {
        let parsed = try PatternParser.parse("fR> . dL*2 Rz", unit: 6)
        XCTAssertEqual(parsed.ticks, 30)
        XCTAssertEqual(parsed.strokes, [
            Stroke(tick: 0, hand: .right, accent: true, ornament: .flam),
            Stroke(tick: 12, hand: .left, ornament: .drag),
            Stroke(tick: 24, hand: .right, ornament: .buzz),
        ])
    }

    func testParserRejectsUnknownTokens() {
        XCTAssertThrowsError(try PatternParser.parse("R X", unit: 6))
    }
}

final class EditorModelTests: XCTestCase {
    func testRoundTripPreservesStrokes() throws {
        let flamTap = try XCTUnwrap(RudimentLibrary.all.first { $0.number == 22 })
        let model = RudimentEditorModel(rudiment: flamTap)
        XCTAssertEqual(model.subdivision, 4)
        XCTAssertEqual(model.makeRudiment().strokes, flamTap.strokes)
    }

    func testResizeKeepsNotesOnGrid() {
        var model = RudimentEditorModel(rudiment: nil)
        model.fillAlternating()          // 2 beats of 16ths
        model.resize(beats: 2, subdivision: 2)
        XCTAssertEqual(model.cells.count, 4)
        XCTAssertEqual(model.cells.compactMap(\.hand), [.right, .right, .right, .right])
    }

    func testToolsToggle() {
        var model = RudimentEditorModel(rudiment: nil)
        model.apply(.right, at: 0)
        model.apply(.accent, at: 0)
        model.apply(.flam, at: 0)
        XCTAssertEqual(model.cells[0], EditorCell(hand: .right, accent: true, ornament: .flam))
        model.apply(.right, at: 0)
        XCTAssertEqual(model.cells[0], EditorCell())
        model.apply(.accent, at: 1)       // no note: ignored
        XCTAssertEqual(model.cells[1], EditorCell())
    }
}

final class SequencerTests: XCTestCase {
    private let sampleRate = 48_000.0

    private func makeCore(_ rudiment: Rudiment, bpm: Double, configure: (inout SequencerCore) -> Void = { _ in }) -> SequencerCore {
        var core = SequencerCore(sampleRate: sampleRate,
                                 samples: SoundBank.makeSamples(sampleRate: sampleRate, metronome: .click))
        core.patterns = [SequencerPattern(rudiment)]
        core.bpm = bpm
        core.countInBeats = 0
        configure(&core)
        return core
    }

    /// Renders `seconds` of audio and returns the left channel.
    private func render(_ core: inout SequencerCore, seconds: Double, frames: Int = 256) -> [Float] {
        var output: [Float] = []
        var left = [Float](repeating: 0, count: frames)
        var right = [Float](repeating: 0, count: frames)
        for _ in 0..<Int(seconds * sampleRate) / frames {
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    core.render(frames: frames, left: l.baseAddress!, right: r.baseAddress!)
                }
            }
            output += left
        }
        return output
    }

    private func onsets(_ signal: [Float], gap: Int) -> [Int] {
        var result: [Int] = []
        var silence = gap
        for (index, value) in signal.enumerated() {
            if value != 0 {
                if silence >= gap { result.append(index) }
                silence = 0
            } else {
                silence += 1
            }
        }
        return result
    }

    func testClickAccentsPackWrapAndRoundTrip() throws {
        var accents = ClickAccents(barBeats: 4, levels: [.strong, .soft, .mute, .normal])
        XCTAssertEqual((0..<4).map { accents[$0] }, [.strong, .soft, .mute, .normal])
        XCTAssertEqual(accents[5], .normal)   // beats past the given levels are normal
        accents[9] = .mute                     // eight stored beats, so 9 is beat 1
        XCTAssertEqual(accents[1], .mute)
        XCTAssertEqual(ClickAccents(barBeats: 9).barBeats, 0)   // unknown lengths follow the cycle
        XCTAssertEqual(accents.barBeat(cycleBeat: 1, beatsBefore: 6), 3)
        XCTAssertEqual(ClickAccents().barBeat(cycleBeat: 1, beatsBefore: 6), 1)
        XCTAssertEqual(ClickLevel.mute.next, .strong)
        let decoded = try JSONDecoder().decode(ClickAccents.self, from: JSONEncoder().encode(accents))
        XCTAssertEqual(decoded, accents)
    }

    func testSubdivisionPatterns() {
        func clicked(_ s: Subdivision) -> [Int] { (0..<s.slots).filter(s.clicks) }
        XCTAssertEqual(clicked(.quarters), [0])
        XCTAssertEqual(clicked(.eighths), [0, 1])
        XCTAssertEqual(clicked(.offbeats), [1])
        XCTAssertEqual(clicked(.triplets), [0, 1, 2])
        XCTAssertEqual(clicked(.shuffle), [0, 2])
        XCTAssertEqual(clicked(.sixteenths), [0, 1, 2, 3])
        XCTAssertEqual(clicked(.sixteenthOffbeats), [1, 3])
        XCTAssertEqual(clicked(.sextuplets), [0, 1, 2, 3, 4, 5])
        XCTAssertTrue(Subdivision.allCases.allSatisfy { Timing.ticksPerBeat % $0.slots == 0 })
    }

    func testMetronomeFollowsBeatAccentsAndSubdivisions() throws {
        let rudiment = try XCTUnwrap(RudimentLibrary.all.first { $0.number == 1 })   // two beats per cycle
        // A three-beat bar over a two-beat cycle: strong, soft, muted, strong, ...
        var bar = makeCore(rudiment, bpm: 120) {
            $0.mix.drumOn = false
            $0.mix.clickAccents = ClickAccents(barBeats: 3, levels: [.strong, .soft, .mute])
        }
        bar.start()
        let signal = render(&bar, seconds: 3.2)
        let clicks = onsets(signal, gap: 2_000)
        let beat = 24_000   // samples per beat at 120 BPM
        // Beats 0, 1, 3, 4: the muted third beat of each bar leaves a gap of two beats.
        XCTAssertGreaterThanOrEqual(clicks.count, 4)
        let gaps = zip(clicks, clicks.dropFirst()).map { ($1 - $0 + beat / 2) / beat }
        XCTAssertEqual(Array(gaps.prefix(3)), [1, 2, 1])
        // The soft beat is quieter than the strong one by its gain.
        func peak(at start: Int) -> Float { signal[start..<min(signal.count, start + 2_000)].map(abs).max() ?? 0 }
        XCTAssertEqual(Double(peak(at: clicks[1]) / peak(at: clicks[0])), 0.45, accuracy: 0.08)

        // Triplets click three times per beat; offbeats only halfway through it.
        var triplets = makeCore(rudiment, bpm: 60) { $0.mix.drumOn = false; $0.mix.subdivision = .triplets }
        triplets.start()
        let tripletClicks = onsets(render(&triplets, seconds: 1.2), gap: 2_000)
        XCTAssertGreaterThanOrEqual(tripletClicks.count, 3)
        XCTAssertEqual(Double(tripletClicks[1] - tripletClicks[0]), 16_000, accuracy: 2)
        XCTAssertEqual(Double(tripletClicks[2] - tripletClicks[1]), 16_000, accuracy: 2)

        var offbeats = makeCore(rudiment, bpm: 60) { $0.mix.drumOn = false; $0.mix.subdivision = .offbeats }
        offbeats.start()
        let offbeatClicks = onsets(render(&offbeats, seconds: 2.2), gap: 2_000)
        var quarters = makeCore(rudiment, bpm: 60) { $0.mix.drumOn = false }
        quarters.start()
        let beatClicks = onsets(render(&quarters, seconds: 2.2), gap: 2_000)
        XCTAssertEqual(Double(offbeatClicks[0] - beatClicks[0]), 24_000, accuracy: 2)
        XCTAssertEqual(Double(offbeatClicks[1] - offbeatClicks[0]), 48_000, accuracy: 2)
    }

    func testMetronomeClicksAreSampleAccurate() throws {
        let rudiment = try XCTUnwrap(RudimentLibrary.all.first { $0.number == 1 })
        var core = makeCore(rudiment, bpm: 120) { $0.mix.drumOn = false }
        core.start()
        let signal = render(&core, seconds: 3)
        let clicks = onsets(signal, gap: 2_000)
        XCTAssertGreaterThanOrEqual(clicks.count, 5)
        let expectedFirst = Int(0.02 * sampleRate) + Int(SequencerCore.latencySeconds * sampleRate)
        XCTAssertEqual(Double(clicks[0]), Double(expectedFirst), accuracy: 1)
        for (a, b) in zip(clicks, clicks.dropFirst()) {
            XCTAssertEqual(Double(b - a), 0.5 * sampleRate, accuracy: 1)
        }
    }

    func testCountInPrecedesPattern() throws {
        let rudiment = try XCTUnwrap(RudimentLibrary.all.first { $0.number == 16 })
        var core = makeCore(rudiment, bpm: 60) { $0.countInBeats = 4 }
        core.start()
        _ = render(&core, seconds: 1.5)
        XCTAssertEqual(core.snapshot().bar?.isCountIn, true)
        _ = render(&core, seconds: 3.5)
        let snapshot = core.snapshot()
        XCTAssertEqual(snapshot.bar?.isCountIn, false)
        XCTAssertEqual(snapshot.rudimentID, rudiment.id)
    }

    func testAccelerationStepsTowardTarget() throws {
        let rudiment = try XCTUnwrap(RudimentLibrary.all.first { $0.number == 1 }) // 2-beat cycle
        var core = makeCore(rudiment, bpm: 100) {
            $0.accel = AccelSettings(enabled: true, mode: .toTarget, startBPM: 120, targetBPM: 126, stepBPM: 2, everyCycles: 1)
        }
        core.start()
        // At 120+ BPM a cycle is <= 1 s; after ~6 s the ramp must have reached and held the target.
        _ = render(&core, seconds: 6)
        XCTAssertEqual(core.snapshot().bpm, 126)
    }

    func testAutoFlipAlternatesLeadHand() throws {
        let rudiment = try XCTUnwrap(RudimentLibrary.all.first { $0.number == 16 })
        var core = makeCore(rudiment, bpm: 120) { $0.autoFlipEvery = 1 }
        core.start()
        var seen = Set<Bool>()
        for _ in 0..<8 {
            _ = render(&core, seconds: 0.5)
            if let bar = core.snapshot().bar { seen.insert(bar.flipped) }
        }
        XCTAssertEqual(seen, [true, false])
    }

    func testRandomModeChangesRudiment() {
        var core = makeCore(RudimentLibrary.all[0], bpm: 200) {
            $0.patterns = RudimentLibrary.all.prefix(10).map(SequencerPattern.init)
            $0.randomEvery = 1
        }
        core.start(seed: 42)
        var seen = Set<String>()
        for _ in 0..<20 {
            _ = render(&core, seconds: 0.5)
            if let id = core.snapshot().rudimentID { seen.insert(id) }
        }
        XCTAssertGreaterThan(seen.count, 3)
    }

    func testSnapshotCycleAndNextPatternDescribeTheAudibleBar() {
        // Short cycles at a fast tempo: generation runs a few bars ahead of what is heard.
        let shortest = RudimentLibrary.all.min { $0.totalTicks < $1.totalTicks }!
        var core = makeCore(shortest, bpm: 240) {
            $0.patterns = RudimentLibrary.all.prefix(10).map(SequencerPattern.init)
            $0.randomEvery = 1
        }
        core.start(seed: 7)
        var checked = 0
        for _ in 0..<200 {
            _ = render(&core, seconds: 0.02)
            let snap = core.snapshot()
            guard let bar = snap.bar, !bar.isCountIn else { continue }
            XCTAssertEqual(snap.cycle, bar.cycle)
            XCTAssertEqual(snap.nextPatternIndex, bar.nextPatternIndex >= 0 ? bar.nextPatternIndex : nil)
            checked += 1
        }
        XCTAssertGreaterThan(checked, 50)
    }

    func testRightHandOnlyMutesLeftStrokes() throws {
        let rudiment = try XCTUnwrap(RudimentLibrary.all.first { $0.number == 1 })
        var both = makeCore(rudiment, bpm: 60) { $0.mix.metronomeOn = false }
        var rightOnly = makeCore(rudiment, bpm: 60) {
            $0.mix.metronomeOn = false
            $0.mix.handMode = .rightOnly
        }
        both.start()
        rightOnly.start()
        let energyBoth = render(&both, seconds: 2).reduce(0) { $0 + $1 * $1 }
        let energyRight = render(&rightOnly, seconds: 2).reduce(0) { $0 + $1 * $1 }
        XCTAssertLessThan(energyRight, energyBoth * 0.75)
        XCTAssertGreaterThan(energyRight, 0)
    }
}

final class GrooveTests: XCTestCase {
    func testAllGroovesBuildAndStayInsideTheBar() {
        for style in GrooveStyle.allCases where style != .off {
            let groove = try! XCTUnwrap(style.groove)
            XCTAssertFalse(groove.hits.isEmpty, style.title)
            for hit in groove.hits {
                XCTAssertLessThan(hit.tick, Double(groove.beats * Timing.ticksPerBeat), style.title)
                if hit.lane == .bass {
                    for root in groove.progression {
                        XCTAssertTrue(Groove.bassRange.contains(root + hit.bassInterval), style.title)
                    }
                }
            }
        }
    }

    func testSoundBankHasEveryBassNote() {
        let samples = SoundBank.makeSamples(sampleRate: 44_100, metronome: .click)
        for semitone in Groove.bassRange {
            XCTAssertFalse(samples[SoundID.bass(semitone)].isEmpty)
        }
        XCTAssertFalse(samples[SoundID.kick.rawValue].isEmpty)
    }

    func testGrooveIsAudibleWithoutDrumsOrMetronome() throws {
        let rudiment = try XCTUnwrap(RudimentLibrary.all.first)
        var core = SequencerCore(sampleRate: 48_000, samples: SoundBank.makeSamples(sampleRate: 48_000, metronome: .click))
        core.patterns = [SequencerPattern(rudiment)]
        core.countInBeats = 0
        core.mix.drumOn = false
        core.mix.metronomeOn = false
        core.mix.groove = .rock
        core.start()
        var left = [Float](repeating: 0, count: 48_000)
        var right = left
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                core.render(frames: 48_000, left: l.baseAddress!, right: r.baseAddress!)
            }
        }
        XCTAssertGreaterThan(left.reduce(0) { $0 + $1 * $1 }, 1)
    }
}

final class ScoreKeeperTests: XCTestCase {
    private func note(_ seconds: Double, _ hand: Hand) -> ExpectedNote {
        ExpectedNote(time: Int64(seconds * 1000), hand: hand, accent: false, strokeIndex: 0, cycle: 0)
    }

    func testGradesByTimingAndHand() throws {
        var keeper = ScoreKeeper(sampleRate: 1000)
        keeper.add([note(1.0, .right), note(1.5, .left), note(2.0, .right), note(2.5, .left)])
        XCTAssertEqual(keeper.tap(hand: .right, at: 1010)?.grade, .perfect)
        XCTAssertEqual(keeper.tap(hand: .left, at: 1440)?.grade, .good)
        XCTAssertEqual(keeper.tap(hand: .left, at: 2000)?.grade, .wrongHand)
        XCTAssertNil(keeper.tap(hand: .left, at: 3000))  // stray
        let missed = keeper.expire(before: 10_000)
        XCTAssertEqual(missed.map(\.grade), [.miss])
        XCTAssertEqual(keeper.judged, 4)
        // The stray tap after the run started counts as a failed attempt.
        XCTAssertEqual(keeper.accuracy, (1 + 0.7 + 0.1 + 0) / 5, accuracy: 1e-9)
        XCTAssertEqual(keeper.maxCombo, 2)
        XCTAssertEqual(keeper.combo, 0)
    }

    func testPrefersMatchingHandWithinWindow() throws {
        var keeper = ScoreKeeper(sampleRate: 1000)
        keeper.add([note(1.0, .right), note(1.06, .left)])
        let judgment = try XCTUnwrap(keeper.tap(hand: .left, at: 1000))
        XCTAssertEqual(judgment.note.hand, .left)
        // 60 ms off when the notes are 60 ms apart: right on the other note, so only OK.
        XCTAssertEqual(judgment.grade, .ok)
    }

    func testExtraHitNearAJudgedNoteDoesNotStealTheNextNote() {
        // 16th-note diddles at 120 BPM (125 ms apart). A bounce 20 ms after a judged stroke is far
        // closer to that stroke than to the next one, so it must not consume the next note.
        var keeper = ScoreKeeper(sampleRate: 1000)
        keeper.checkHands = false
        keeper.penalizeStrays = false
        keeper.add([note(1.0, .right), note(1.125, .right), note(1.25, .left), note(1.375, .left)])
        XCTAssertEqual(keeper.tap(hand: nil, at: 1000)?.grade, .perfect)
        XCTAssertNil(keeper.tap(hand: nil, at: 1020))
        XCTAssertEqual(keeper.tap(hand: nil, at: 1125)?.grade, .perfect)
    }

    func testGradesTightenWhenNotesAreCloserThanTheWindows() throws {
        // 16ths at 240 BPM are ~62 ms apart: a tap halfway between two notes is not "Perfect".
        var keeper = ScoreKeeper(sampleRate: 1000)
        keeper.add([note(1.0, .right), note(1.062, .left), note(1.124, .right), note(1.186, .left)])
        XCTAssertEqual(keeper.tap(hand: .right, at: 1031)?.grade, .ok)
        XCTAssertEqual(keeper.tap(hand: .left, at: 1072)?.grade, .perfect)
    }

    func testCalibrationKeepsItsWideWindow() {
        // 160 BPM clicks are 375 ms apart; calibration must still catch a tap 200 ms early.
        var keeper = ScoreKeeper(sampleRate: 1000)
        keeper.checkHands = false
        keeper.windows.ok = 0.3
        keeper.limitsReachToNeighbors = false
        keeper.add([note(1.0, .right), note(1.375, .right), note(1.75, .right)])
        XCTAssertEqual(keeper.tap(hand: nil, at: 800)?.note.time, 1000)
    }

    func testReachIsBoundedSeparatelyOnEachSide() {
        // A close previous note must not shrink the window toward a distant next note.
        var keeper = ScoreKeeper(sampleRate: 1000)
        keeper.add([note(1.0, .right), note(1.125, .right), note(1.5, .right)])
        _ = keeper.tap(hand: .right, at: 1000)
        XCTAssertEqual(keeper.tap(hand: .right, at: 1195)?.note.time, 1125)
    }

    func testGradesStayFairAtCommonTempos() {
        // 16ths at 160 BPM (~94 ms apart): 30 ms off is still Perfect, as with fixed windows.
        var keeper = ScoreKeeper(sampleRate: 1000)
        keeper.add([note(1.0, .right), note(1.094, .left), note(1.188, .right)])
        XCTAssertEqual(keeper.tap(hand: .left, at: 1124)?.grade, .perfect)
    }

    func testGradeUsesTheGapOnTheSideOfTheTap() {
        // A note 20 ms after the previous one but 480 ms before the next: a 30 ms late tap is Perfect.
        var keeper = ScoreKeeper(sampleRate: 1000)
        keeper.checkHands = false
        keeper.add([note(1.0, .right), note(1.02, .left), note(1.5, .right)])
        _ = keeper.tap(hand: nil, at: 1000)
        let judgment = keeper.tap(hand: nil, at: 1050)
        XCTAssertEqual(judgment?.note.time, 1020)
        XCTAssertEqual(judgment?.grade, .perfect)
    }

    func testStarThresholds() {
        XCTAssertEqual(ScoreKeeper.stars(for: 0.5), 0)
        XCTAssertEqual(ScoreKeeper.stars(for: 0.7), 1)
        XCTAssertEqual(ScoreKeeper.stars(for: 0.9), 2)
        XCTAssertEqual(ScoreKeeper.stars(for: 0.97), 3)
    }

    func testMedianOffset() {
        var keeper = ScoreKeeper(sampleRate: 1000)
        keeper.checkHands = false
        keeper.add([note(1, .right), note(2, .right), note(3, .right)])
        _ = keeper.tap(hand: nil, at: 1030)
        _ = keeper.tap(hand: nil, at: 2050)
        _ = keeper.tap(hand: nil, at: 2990)
        XCTAssertEqual(keeper.medianOffsetMs ?? 0, 30, accuracy: 1e-9)
    }
}

final class ChallengeEngineTests: XCTestCase {
    func testCycleLimitedRunFinishesAndLogsExpectedNotes() throws {
        let rudiment = try XCTUnwrap(RudimentLibrary.all.first { $0.number == 16 }) // 8 strokes / 2 beats
        let rate = 48_000.0
        var core = SequencerCore(sampleRate: rate, samples: SoundBank.makeSamples(sampleRate: rate, metronome: .click))
        core.patterns = [SequencerPattern(rudiment)]
        core.bpm = 120
        core.countInBeats = 4
        core.stopAfterCycles = 3
        core.logExpected = true
        core.start()
        var expected: [ExpectedNote] = []
        var left = [Float](repeating: 0, count: 512)
        var right = left
        var finished = false
        for _ in 0..<Int(10 * rate / 512) {
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    core.render(frames: 512, left: l.baseAddress!, right: r.baseAddress!)
                }
            }
            expected += core.drainExpected()
            if core.snapshot().finished { finished = true; break }
        }
        XCTAssertTrue(finished)
        XCTAssertEqual(expected.count, 3 * rudiment.strokes.count)
        // 120 BPM: a 16th note lasts 0.125 s; first stroke follows the 2 s count-in.
        let start = 0.02 * rate + 2 * rate
        XCTAssertEqual(Double(expected[0].time), start, accuracy: 1)
        XCTAssertEqual(Double(expected[1].time - expected[0].time), 0.125 * rate, accuracy: 1)
        XCTAssertEqual(expected.map(\.hand).prefix(8), [.right, .left, .right, .right, .left, .right, .left, .left])
    }

    func testHostTimeMapping() throws {
        let rate = 48_000.0
        var core = SequencerCore(sampleRate: rate, samples: SoundBank.makeSamples(sampleRate: rate, metronome: .click))
        core.outputLatencySamples = 480
        var left = [Float](repeating: 0, count: 256)
        var right = left
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                core.render(frames: 256, left: l.baseAddress!, right: r.baseAddress!, hostSeconds: 100)
            }
        }
        // Host 100 is when sample 0 reaches the hardware; route latency (480) delays it further.
        let latency = Double(Int64(SequencerCore.latencySeconds * rate))
        XCTAssertEqual(core.musicalSample(atHostSeconds: 100.5), 24_000 - 480 - latency, accuracy: 1e-6)
    }
}

final class SettingsCompatibilityTests: XCTestCase {
    func testOldAccentAndSubdivisionSwitchesCarryOver() throws {
        let old = #"{"accentFirstBeat":false,"subdivisionClicks":true}"#
        let migrated = try JSONDecoder().decode(PracticeSettings.self, from: Data(old.utf8))
        XCTAssertEqual(migrated.clickAccents, ClickAccents(levels: [.normal]))
        XCTAssertEqual(migrated.subdivision, .eighths)
        let fresh = try JSONDecoder().decode(PracticeSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(fresh.clickAccents, ClickAccents())
        XCTAssertEqual(fresh.subdivision, .quarters)
        XCTAssertFalse(fresh.pedal.enabled)

        var custom = PracticeSettings()
        custom.clickAccents = ClickAccents(barBeats: 3, levels: [.strong, .soft, .mute])
        custom.subdivision = .shuffle
        custom.pedal.enabled = true
        custom.pedal.right = .nextRudiment
        let back = try JSONDecoder().decode(PracticeSettings.self, from: JSONEncoder().encode(custom))
        XCTAssertEqual(back, custom)
    }

    func testOldSettingsDecodeWithDefaultsForNewKeys() throws {
        let old = #"{"drumSoundOn":false,"metronomeVolume":0.3,"countInBeats":2}"#
        let settings = try JSONDecoder().decode(PracticeSettings.self, from: Data(old.utf8))
        XCTAssertFalse(settings.drumSoundOn)
        XCTAssertEqual(settings.metronomeVolume, 0.3)
        XCTAssertEqual(settings.countInBeats, 2)
        XCTAssertEqual(settings.groove, .off)
        XCTAssertEqual(settings.inputOffsetMs, 0)
    }

    func testRoundTrip() throws {
        var settings = PracticeSettings()
        settings.groove = .funk
        settings.inputOffsetMs = 45
        let decoded = try JSONDecoder().decode(PracticeSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(decoded, settings)
    }
}

final class ReviewRegressionTests: XCTestCase {
    func testMashingBothPadsCannotReachFullAccuracy() {
        var keeper = ScoreKeeper(sampleRate: 1000)
        let notes = (0..<8).map { i in
            ExpectedNote(time: Int64(1000 + i * 500), hand: i.isMultiple(of: 2) ? .right : .left,
                         accent: false, strokeIndex: i, cycle: 0)
        }
        keeper.add(notes)
        for note in notes {
            _ = keeper.tap(hand: .left, at: Double(note.time))
            _ = keeper.tap(hand: .right, at: Double(note.time))
        }
        XCTAssertLessThan(keeper.accuracy, ScoreKeeper.ladderPassAccuracy)
    }

    func testCountInTapsAreNotPenalized() {
        var keeper = ScoreKeeper(sampleRate: 1000)
        keeper.add([ExpectedNote(time: 5000, hand: .right, accent: false, strokeIndex: 0, cycle: 0)])
        XCTAssertNil(keeper.tap(hand: .right, at: 1000))
        XCTAssertEqual(keeper.tap(hand: .right, at: 5000)?.grade, .perfect)
        XCTAssertEqual(keeper.accuracy, 1)
    }

    func testExpectedNotesAreNotLoggedOutsideGames() throws {
        let rate = 48_000.0
        var core = SequencerCore(sampleRate: rate, samples: SoundBank.makeSamples(sampleRate: rate, metronome: .click))
        core.patterns = [SequencerPattern(try XCTUnwrap(RudimentLibrary.all.first))]
        core.countInBeats = 0
        core.start()
        var left = [Float](repeating: 0, count: 48_000)
        var right = left
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                core.render(frames: 48_000, left: l.baseAddress!, right: r.baseAddress!)
            }
        }
        XCTAssertTrue(core.drainExpected().isEmpty)
        XCTAssertLessThanOrEqual(left.map(abs).max() ?? 0, 1)
    }

    func testSoftLimiterIsTransparentThenBounded() {
        XCTAssertEqual(SequencerCore.softLimit(0.3), 0.3)
        XCTAssertEqual(SequencerCore.softLimit(-0.4), -0.4)
        XCTAssertLessThan(SequencerCore.softLimit(5), 1)
        XCTAssertGreaterThan(SequencerCore.softLimit(-5), -1)
    }

    func testNestedSettingsDecodePartially() throws {
        let json = #"{"accel":{"enabled":true,"startBPM":70},"random":{"categories":["rolls","unknown"]}}"#
        let settings = try JSONDecoder().decode(PracticeSettings.self, from: Data(json.utf8))
        XCTAssertTrue(settings.accel.enabled)
        XCTAssertEqual(settings.accel.startBPM, 70)
        XCTAssertEqual(settings.accel.targetBPM, AccelSettings().targetBPM)
        XCTAssertEqual(settings.random.categories, [.rolls])
        XCTAssertEqual(settings.random.everyCycles, RandomSettings().everyCycles)
    }

    func testSettingsWithUndecodableCategoryElementFinish() {
        // A category element that is neither a known case nor a string used to stall the unkeyed
        // container forever. Decode off the main thread so a regression fails instead of hanging.
        let json = #"{"random":{"categories":[1,"rolls",null,{"x":1}]}}"#
        let done = expectation(description: "decoded")
        let categories = OSAllocatedUnfairLock<Set<RudimentCategory>?>(initialState: nil)
        DispatchQueue.global().async {
            let decoded = (try? JSONDecoder().decode(PracticeSettings.self, from: Data(json.utf8)))?.random.categories
            categories.withLock { $0 = decoded }
            done.fulfill()
        }
        wait(for: [done], timeout: 2)
        XCTAssertEqual(categories.withLock { $0 }, [.rolls])
    }
}

final class RealtimeBridgeTests: XCTestCase {
    private let rate = 48_000.0

    private func makeBridge() -> RealtimeBridge {
        RealtimeBridge(core: SequencerCore(sampleRate: rate,
                                           samples: SoundBank.makeSamples(sampleRate: rate, metronome: .click)))
    }

    private func render(_ bridge: RealtimeBridge, buffers: Int, frames: Int = 512, host: Double? = nil) {
        var left = [Float](repeating: 0, count: frames)
        var right = left
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                for i in 0..<buffers {
                    bridge.render(frames: frames, left: l.baseAddress!, right: r.baseAddress!,
                                  hostSeconds: host.map { $0 + Double(i * frames) / rate })
                }
            }
        }
    }

    func testCommandsReachTheAudioThreadAndStateComesBack() throws {
        let bridge = makeBridge()
        let rudiment = try XCTUnwrap(RudimentLibrary.all.first { $0.number == 16 })
        bridge.send(.setPatterns([SequencerPattern(rudiment)], index: 0, generation: 7, refreshRandom: false))
        bridge.send(.setConfig(SequencerConfig(countInBeats: 0, logExpected: true)))
        bridge.send(.setBPM(120))
        bridge.send(.start(seed: nil))
        render(bridge, buffers: 200)  // ~2.1 s
        let snapshot = bridge.publishedState().snapshot(atHostSeconds: nil)
        XCTAssertTrue(snapshot.isRunning)
        XCTAssertEqual(snapshot.run, 1)
        XCTAssertEqual(snapshot.generation, 7)
        XCTAssertEqual(snapshot.patternIndex, 0)
        XCTAssertEqual(snapshot.bpm, 120)
        let notes = bridge.drainExpected()
        XCTAssertGreaterThanOrEqual(notes.count, 16)
        XCTAssertTrue(notes.allSatisfy { $0.run == 1 })

        bridge.send(.stop)
        render(bridge, buffers: 1)
        XCTAssertFalse(bridge.publishedState().isRunning)
    }

    func testReplacedValuesAreReturnedForReleaseOffTheAudioThread() throws {
        let bridge = makeBridge()
        let a = SequencerPattern(try XCTUnwrap(RudimentLibrary.all.first))
        let b = SequencerPattern(try XCTUnwrap(RudimentLibrary.all.last))
        bridge.send(.setPatterns([a], index: 0, generation: 1, refreshRandom: false))
        render(bridge, buffers: 1)
        bridge.send(.setPatterns([b], index: 0, generation: 2, refreshRandom: false))
        render(bridge, buffers: 2)   // Second render hands the garbage back to the mailbox.
        // Without a leak, the next send collects it; the bridge keeps working.
        bridge.send(.setBPM(90))
        render(bridge, buffers: 1)
        XCTAssertEqual(bridge.publishedState().generation, 2)
        XCTAssertEqual(bridge.publishedState().bpm, 90)
    }

    func testSettingsSentWhileNotRenderingCoalesce() throws {
        // A stopped engine is paused, so nothing drains the mailbox while the user edits settings.
        let bridge = makeBridge()
        let patterns = RudimentLibrary.all.map { [SequencerPattern($0)] }
        for i in 0..<300 {
            bridge.send(.setBPM(Double(60 + i % 100)))
            bridge.send(.setPatterns(patterns[i % patterns.count], index: 0, generation: i, refreshRandom: i == 5))
        }
        bridge.send(.setBPM(123))
        XCTAssertLessThanOrEqual(bridge.pendingCommandCountForTesting, 2)
        bridge.send(.start(seed: 1))
        bridge.send(.setBPM(150))   // Not merged across start: start must see the 123 it was queued after.
        XCTAssertEqual(bridge.pendingCommandCountForTesting, 4)
        render(bridge, buffers: 1)
        XCTAssertEqual(bridge.publishedState().bpm, 150)
        XCTAssertEqual(bridge.publishedState().generation, 299)
    }

    func testCoalescingKeepsPatternsAfterTheConfigTheyDependOn() throws {
        // refreshRandom reads randomEvery from the config, so patterns must not jump ahead of it.
        let bridge = makeBridge()
        let pool = RudimentLibrary.all.prefix(4).map(SequencerPattern.init)
        bridge.send(.setPatterns(Array(pool), index: 0, generation: 1, refreshRandom: true))
        bridge.send(.setConfig(SequencerConfig(randomEvery: 1)))
        bridge.send(.setPatterns(Array(pool), index: 0, generation: 2, refreshRandom: true))
        render(bridge, buffers: 1)
        XCTAssertGreaterThanOrEqual(bridge.publishedState().nextPatternIndex, 0)
    }

    func testDelayedTriggerWaitsItsTurn() {
        let bridge = makeBridge()
        render(bridge, buffers: 1)
        bridge.send(.trigger(sound: SoundID.snareRight.rawValue, gain: 1, pan: 0, delay: 600))
        var left = [Float](repeating: 0, count: 1_024)
        var right = left
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                bridge.render(frames: 1_024, left: l.baseAddress!, right: r.baseAddress!, hostSeconds: nil)
            }
        }
        XCTAssertEqual(left.prefix(600).map(abs).max() ?? 1, 0)
        XCTAssertGreaterThan(left.suffix(from: 600).prefix(64).map(abs).max() ?? 0, 0.01)
    }

    func testTriggerPlaysAtOnceEvenWhileStopped() {
        let bridge = makeBridge()
        render(bridge, buffers: 1)
        bridge.send(.trigger(sound: GameSound.pad(.left).sound.rawValue, gain: 1, pan: GameSound.pad(.left).pan, delay: 0))
        var left = [Float](repeating: 0, count: 256)
        var right = left
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                bridge.render(frames: 256, left: l.baseAddress!, right: r.baseAddress!, hostSeconds: nil)
            }
        }
        XCTAssertGreaterThan(left.prefix(32).map(abs).max() ?? 0, 0.01)   // within the first frames
        XCTAssertGreaterThan(left.map(abs).max() ?? 0, right.map(abs).max() ?? 0)   // the left pad sounds left
        XCTAssertFalse(bridge.publishedState().isRunning)

        // Starting cuts a sound still ringing (a result fanfare before a retry); the count-in comes later.
        bridge.send(.trigger(sound: GameSound.fullCombo.sound.rawValue, gain: 1, pan: 0, delay: 0))
        render(bridge, buffers: 1, frames: 256)
        bridge.send(.setPatterns([SequencerPattern(RudimentLibrary.all[0])], index: 0, generation: 1, refreshRandom: false))
        bridge.send(.start(seed: nil))
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                bridge.render(frames: 256, left: l.baseAddress!, right: r.baseAddress!, hostSeconds: nil)
            }
        }
        XCTAssertEqual(left.map(abs).max() ?? 1, 0)
    }

    func testGameSoundsAreSynthesizedAtTheirLength() {
        let samples = SoundBank.makeSamples(sampleRate: rate, metronome: .click)
        let sounds: [GameSound] = [.pad(.right), .star(0), .star(1), .star(2), .rank(top: false), .rank(top: true),
                                   .fullCombo, .levelUp]
        for sound in sounds {
            let wave = samples[sound.sound.rawValue]
            XCTAssertEqual(Double(wave.count) / rate, sound.seconds, accuracy: 0.001, "\(sound)")
            let peak = wave.map(abs).max() ?? 0
            XCTAssertGreaterThan(peak, 0.3, "\(sound)")
            XCTAssertLessThanOrEqual(peak, 1, "\(sound)")
        }
        XCTAssertEqual(Set(sounds.map(\.sound)).count, sounds.count)
    }

    func testSteadyStateRenderingDoesNotGrowTheHeap() throws {
        let bridge = makeBridge()
        let rudiment = try XCTUnwrap(RudimentLibrary.all.first { $0.number == 40 }) // drags: many events
        bridge.send(.setPatterns([SequencerPattern(rudiment)], index: 0, generation: 1, refreshRandom: false))
        var mix = MixSettings()
        mix.groove = .funk
        mix.subdivision = .sixteenths
        mix.clickAccents = ClickAccents(barBeats: 3, levels: [.strong, .soft, .mute])
        bridge.send(.setMix(mix, mix.groove.groove))
        bridge.send(.setConfig(SequencerConfig(autoFlipEvery: 1, randomEvery: 0, countInBeats: 0, logExpected: true)))
        bridge.send(.setBPM(240))
        bridge.send(.start(seed: 1))
        render(bridge, buffers: 400, host: 10)     // warm up and fill the expected-note buffers
        // Two windows of ~21 s of dense audio each. The statistics are process-wide, so other threads
        // (XCTest, background file writes) add a few blocks (3–7 observed), and a fresh process sometimes
        // makes a one-off burst of ~50 in one window. A leak shows up in both windows; the smaller growth
        // is the render path's. Each window renders ~40 bars, so even one leak per bar fails.
        var growth: [(blocks: Int, bytes: Int)] = []
        for window in 0..<2 {
            var before = malloc_statistics_t()
            malloc_zone_statistics(nil, &before)
            render(bridge, buffers: 2_000, host: 20 + Double(window) * 30)
            var after = malloc_statistics_t()
            malloc_zone_statistics(nil, &after)
            growth.append((Int(after.blocks_in_use) - Int(before.blocks_in_use),
                           Int(after.size_in_use) - Int(before.size_in_use)))
        }
        // One window has to stay under both limits; minima taken separately could come from different ones.
        XCTAssertTrue(growth.contains { $0.blocks < 20 && $0.bytes < 8 * 1024 }, "heap growth per window: \(growth)")
    }

    func testRenderNeverWaitsForTheMainThread() throws {
        let bridge = makeBridge()
        bridge.send(.setPatterns([SequencerPattern(try XCTUnwrap(RudimentLibrary.all.first))], index: 0,
                                 generation: 1, refreshRandom: false))
        bridge.send(.setConfig(SequencerConfig(countInBeats: 0)))
        bridge.send(.start(seed: nil))
        render(bridge, buffers: 1)
        // Hold the mailbox lock from another thread while rendering: render must still return promptly.
        let holding = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            _ = bridge.drainExpected()  // warm-up, takes and releases the lock
            bridge.holdLockForTesting { holding.signal(); release.wait() }
        }
        holding.wait()
        let start = Date()
        render(bridge, buffers: 50)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
        release.signal()
    }
}

final class OnsetDetectorTests: XCTestCase {
    private let rate = 48_000.0

    /// Background noise plus decaying noise bursts ("pad hits") at the given times.
    private func signal(seconds: Double, hits: [(time: Double, amplitude: Float)], noise: Float = 0.002,
                        decay: Double = 0.015) -> [Float] {
        var out = [Float](repeating: 0, count: Int(seconds * rate))
        var state: UInt32 = 12345
        func rnd() -> Float {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Float(Int32(bitPattern: state)) / Float(Int32.max)
        }
        for i in out.indices { out[i] = rnd() * noise }
        for hit in hits {
            let start = Int(hit.time * rate)
            for i in 0..<Int(0.12 * rate) where start + i < out.count {
                out[start + i] += rnd() * hit.amplitude * Float(exp(-Double(i) / rate / decay))
            }
        }
        return out
    }

    private func detect(_ samples: [Float], sensitivity: Double = 0.6, chunk: Int = 512) -> [Double] {
        var detector = OnsetDetector(sampleRate: rate, sensitivity: sensitivity)
        var onsets: [OnsetDetector.Onset] = []
        var start = 0
        while start < samples.count {
            let end = min(samples.count, start + chunk)
            onsets += detector.process(Array(samples[start..<end]))
            start = end
        }
        return onsets.map { Double($0.sample) / rate }
    }

    func testDetectsSixteenthNotesAccurately() {
        let times = (0..<16).map { 0.5 + Double($0) * 0.125 }   // 16ths at 120 BPM
        let found = detect(signal(seconds: 3, hits: times.map { ($0, 0.5) }))
        XCTAssertEqual(found.count, times.count)
        for (a, b) in zip(found, times) {
            XCTAssertEqual(a, b, accuracy: 0.003)
        }
    }

    func testFlamYieldsOneOnsetAtTheMainStroke() {
        let found = detect(signal(seconds: 1.5, hits: [(0.5, 0.12), (0.528, 0.6)]))
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first ?? 0, 0.528, accuracy: 0.004)
    }

    func testIgnoresBackgroundNoiseAndQuietTapsAtLowSensitivity() {
        XCTAssertTrue(detect(signal(seconds: 2, hits: [], noise: 0.01)).isEmpty)
        XCTAssertTrue(detect(signal(seconds: 2, hits: [(0.5, 0.02)]), sensitivity: 0.1).isEmpty)
        XCTAssertEqual(detect(signal(seconds: 2, hits: [(0.5, 0.02)]), sensitivity: 0.9).count, 1)
    }

    func testFastThirtySecondsAt100BPM() {
        let times = (0..<16).map { 0.5 + Double($0) * 0.075 }   // 32nds at 100 BPM
        let found = detect(signal(seconds: 2.5, hits: times.map { ($0, 0.5) }, decay: 0.01))
        XCTAssertEqual(found.count, times.count)
    }

    func testSustainedThirtySecondsAt120BPM() {
        let times = (0..<16).map { 0.5 + Double($0) * 0.0625 }  // 32nds at 120 BPM, ringing pad
        let found = detect(signal(seconds: 2.5, hits: times.map { ($0, 0.5) }, decay: 0.015))
        XCTAssertEqual(found.count, times.count)
    }

    func testRecoversWhenNoiseStartsMidRun() {
        var s = signal(seconds: 4, hits: (0..<16).map { (0.3 + Double($0) * 0.22, 0.5) })
        var state: UInt32 = 99
        for i in Int(1.0 * rate)..<s.count {   // ±0.02 room noise from 1 s on
            state = state &* 1_664_525 &+ 1_013_904_223
            s[i] += Float(Int32(bitPattern: state)) / Float(Int32.max) * 0.02
        }
        XCTAssertEqual(detect(s).count, 16)
    }

    func testNoiseFromTheStart() {
        let hits = (0..<16).map { (0.6 + Double($0) * 0.2, Float(0.5)) }
        XCTAssertEqual(detect(signal(seconds: 4, hits: hits, noise: 0.02)).count, 16)
    }

    func testDragYieldsOneOnsetAtTheMainStroke() {
        // Grace notes at the sequencer's drag offsets, nearly as loud as the main stroke.
        let main = 0.6
        let hits: [(time: Double, amplitude: Float)] = [
            (main - SequencerCore.dragGraceSeconds.0, 0.4), (main - SequencerCore.dragGraceSeconds.1, 0.4), (main, 0.5),
        ]
        let found = detect(signal(seconds: 1.5, hits: hits))
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first ?? 0, main, accuracy: 0.004)
    }

    func testAccentsAndGhostNotes() {
        let times = (0..<16).map { 0.5 + Double($0) * 0.125 }
        let hits = times.enumerated().map { ($0.element, Float($0.offset.isMultiple(of: 4) ? 0.8 : 0.08)) }
        XCTAssertEqual(detect(signal(seconds: 3, hits: hits)).count, 16)
    }

    func testChunkSizeDoesNotChangeResults() {
        let s = signal(seconds: 2, hits: [(0.3, 0.4), (0.7, 0.2), (0.71, 0.5), (1.2, 0.3)])
        XCTAssertEqual(detect(s, chunk: 64), detect(s, chunk: 4800))
    }
}

final class MicrophoneJudgingTests: XCTestCase {
    func testMicrophoneModeIgnoresHandsAndStrays() {
        var keeper = ScoreKeeper(sampleRate: 1000)
        keeper.checkHands = false
        keeper.penalizeStrays = false
        keeper.add([ExpectedNote(time: 1000, hand: .left, accent: false, strokeIndex: 0, cycle: 0),
                    ExpectedNote(time: 1500, hand: .right, accent: false, strokeIndex: 1, cycle: 0)])
        XCTAssertEqual(keeper.tap(hand: nil, at: 1005)?.grade, .perfect)
        XCTAssertNil(keeper.tap(hand: nil, at: 1250))       // room noise between notes
        XCTAssertEqual(keeper.tap(hand: nil, at: 1540)?.grade, .good)
        XCTAssertEqual(keeper.accuracy, (1 + 0.7) / 2, accuracy: 1e-9)
    }

    func testMicrophoneHearsFlamGraceAndStrokeAsOneOnTimeNote() {
        var keeper = ScoreKeeper(sampleRate: 1000)
        keeper.checkHands = false
        keeper.penalizeStrays = false
        keeper.acceptsGraceHits = true
        keeper.add([ExpectedNote(time: 1000, hand: .right, accent: true, strokeIndex: 0, cycle: 0, graceLead: 28),
                    ExpectedNote(time: 1094, hand: .left, accent: false, strokeIndex: 1, cycle: 0)])
        let grace = keeper.tap(hand: nil, at: 972)
        XCTAssertEqual(grace?.grade, .perfect)
        XCTAssertEqual(grace?.offsetMs ?? .nan, 0, accuracy: 1e-9)
        XCTAssertNil(keeper.tap(hand: nil, at: 1000))   // the stroke itself, already counted
        XCTAssertEqual(keeper.tap(hand: nil, at: 1094)?.grade, .perfect)
    }

    func testGraceLeadDoesNotPullAHitOffThePreviousNote() {
        // A hit 40 ms after a note is that note's, even if the next note's drag starts 58 ms early.
        var keeper = ScoreKeeper(sampleRate: 1000)
        keeper.checkHands = false
        keeper.penalizeStrays = false
        keeper.acceptsGraceHits = true
        keeper.add([ExpectedNote(time: 1000, hand: .right, accent: false, strokeIndex: 0, cycle: 0),
                    ExpectedNote(time: 1125, hand: .left, accent: false, strokeIndex: 1, cycle: 0, graceLead: 58)])
        XCTAssertEqual(keeper.tap(hand: nil, at: 1040)?.note.time, 1000)
    }

    func testSequencerReportsGraceLeadForFlamsAndDrags() throws {
        let rate = 48_000.0
        for number in [20, 31] {   // Flam, Drag
            let rudiment = try XCTUnwrap(RudimentLibrary.all.first { $0.number == number })
            var core = SequencerCore(sampleRate: rate, samples: SoundBank.makeSamples(sampleRate: rate, metronome: .click))
            core.patterns = [SequencerPattern(rudiment)]
            core.bpm = 80
            core.countInBeats = 0
            core.logExpected = true
            core.start()
            var left = [Float](repeating: 0, count: 512)
            var right = left
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    core.render(frames: 512, left: l.baseAddress!, right: r.baseAddress!)
                }
            }
            let notes = core.drainExpected()
            let graced = rudiment.strokes.indices.filter { rudiment.strokes[$0].ornament == .flam || rudiment.strokes[$0].ornament == .drag }
            XCTAssertFalse(graced.isEmpty)
            for note in notes {
                XCTAssertEqual(note.graceLead > 0, graced.contains(note.strokeIndex), "rudiment \(number) stroke \(note.strokeIndex)")
            }
        }
    }

    func testMicrophoneSettingsDefaultForOldData() throws {
        let old = #"{"inputOffsetMs":40}"#
        let settings = try JSONDecoder().decode(PracticeSettings.self, from: Data(old.utf8))
        XCTAssertEqual(settings.challengeInput, .touch)
        XCTAssertEqual(settings.micOffsetMs, 0)
        XCTAssertTrue(settings.micEchoCancellation)
        XCTAssertEqual(settings.activeInputOffsetMs, 40)
    }

    /// End to end: the sequencer's expected notes judged against detector onsets of a synthetic
    /// recording of those same strokes, mapped through sample time.
    func testDetectorOnsetsMatchSequencerNotes() throws {
        let rate = 48_000.0
        let rudiment = try XCTUnwrap(RudimentLibrary.all.first { $0.number == 16 })
        var core = SequencerCore(sampleRate: rate, samples: SoundBank.makeSamples(sampleRate: rate, metronome: .click))
        core.patterns = [SequencerPattern(rudiment)]
        core.bpm = 100
        core.countInBeats = 4   // as in the app; the detector also settles during the count-in
        core.stopAfterCycles = 4
        core.logExpected = true
        core.start()
        var left = [Float](repeating: 0, count: 512)
        var right = left
        var expected: [ExpectedNote] = []
        for _ in 0..<Int(8 * rate / 512) {
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    core.render(frames: 512, left: l.baseAddress!, right: r.baseAddress!)
                }
            }
            expected += core.drainExpected()
        }
        XCTAssertEqual(expected.count, 32)
        // "Record" a player hitting each note 12 ms late.
        var recording = [Float](repeating: 0, count: Int(10 * rate))
        for note in expected {
            let start = Int(note.time) + Int(0.012 * rate)
            for i in 0..<Int(0.05 * rate) where start + i < recording.count {
                recording[start + i] += (i.isMultiple(of: 2) ? 0.5 : -0.5) * Float(exp(-Double(i) / rate / 0.01))
            }
        }
        var detector = OnsetDetector(sampleRate: rate)
        let onsets = detector.process(recording)
        var keeper = ScoreKeeper(sampleRate: rate)
        keeper.checkHands = false
        keeper.penalizeStrays = false
        keeper.add(expected)
        for onset in onsets { _ = keeper.tap(hand: nil, at: Double(onset.sample)) }
        _ = keeper.expire(before: .infinity)
        XCTAssertEqual(keeper.counts[.perfect], 32)
        XCTAssertEqual(keeper.medianOffsetMs ?? 0, 12, accuracy: 2)
    }
}

final class GapAndRoutineEngineTests: XCTestCase {
    private let rate = 48_000.0

    private func makeCore() -> SequencerCore {
        var core = SequencerCore(sampleRate: rate, samples: SoundBank.makeSamples(sampleRate: rate, metronome: .click))
        core.countInBeats = 0
        return core
    }

    /// Renders and returns, per generated bar, whether it was a gap bar and its audio energy.
    private func run(_ core: inout SequencerCore, seconds: Double) -> [(bar: BarInfo, energy: Float)] {
        var result: [(BarInfo, Float)] = []
        var left = [Float](repeating: 0, count: 480)
        var right = left
        var current: BarInfo?
        var energy: Float = 0
        for _ in 0..<Int(seconds * rate / 480) {
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    core.render(frames: 480, left: l.baseAddress!, right: r.baseAddress!)
                }
            }
            let bar = core.snapshot().bar
            if bar?.startSample != current?.startSample {
                if let current { result.append((current, energy)) }
                current = bar
                energy = 0
            }
            energy += left.reduce(0) { $0 + $1 * $1 }
        }
        return result
    }

    func testGapClickSilencesEveryOtherPairOfCycles() throws {
        var core = makeCore()
        core.patterns = [SequencerPattern(try XCTUnwrap(RudimentLibrary.all.first))]   // 2-beat cycle
        core.bpm = 240
        core.config.gapPlayCycles = 2
        core.config.gapMuteCycles = 2
        core.start()
        let bars = run(&core, seconds: 8).filter { !$0.bar.isCountIn }
        XCTAssertGreaterThanOrEqual(bars.count, 8)
        for item in bars.prefix(8) {
            XCTAssertEqual(item.bar.isGap, item.bar.cycle % 4 >= 2, "cycle \(item.bar.cycle)")
        }
        // Bars are split at the audible position, so a gap bar can still hold the previous bar's ring-out;
        // compare against played bars instead of expecting digital silence.
        let played = bars.prefix(8).filter { !$0.bar.isGap }.map(\.energy)
        let gaps = bars.prefix(8).filter { $0.bar.isGap }.map(\.energy)
        XCTAssertLessThan(gaps.max() ?? 0, (played.min() ?? 0) * 0.3)
        // The second bar of each gap has nothing left ringing.
        XCTAssertTrue(bars.prefix(8).filter { $0.bar.cycle % 4 == 3 }.allSatisfy { $0.energy < 0.01 })
    }

    func testRoutinePlaysStepsInOrderWithTempoAndFinishes() throws {
        var core = makeCore()
        let a = try XCTUnwrap(RudimentLibrary.all.first { $0.number == 1 })
        let b = try XCTUnwrap(RudimentLibrary.all.first { $0.number == 16 })
        core.patterns = [SequencerPattern(a), SequencerPattern(b)]
        core.routine = [RoutineStepPlan(patternIndex: 0, cycles: 2, bpm: 200),
                        RoutineStepPlan(patternIndex: 1, cycles: 3, bpm: 220)]
        core.start()
        var finished = false
        var bars: [BarInfo] = []
        var left = [Float](repeating: 0, count: 480)
        var right = left
        for _ in 0..<Int(10 * rate / 480) {
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    core.render(frames: 480, left: l.baseAddress!, right: r.baseAddress!)
                }
            }
            let snap = core.snapshot()
            if let bar = snap.bar, bars.last?.startSample != bar.startSample { bars.append(bar) }
            if snap.finished { finished = true; break }
        }
        XCTAssertTrue(finished)
        XCTAssertEqual(bars.map(\.routineStep), [0, 0, 1, 1, 1])
        XCTAssertEqual(bars.map(\.patternIndex), [0, 0, 1, 1, 1])
        XCTAssertEqual(bars.map(\.bpm), [200, 200, 220, 220, 220])
        XCTAssertEqual(bars.map(\.cycleInStep), [0, 1, 0, 1, 2])
    }
}

final class RoutineLibraryTests: XCTestCase {
    func testBuiltInRoutinesReferenceExistingRudiments() {
        let ids = Set(RudimentLibrary.all.map(\.id))
        for routine in RoutineLibrary.all {
            XCTAssertTrue(routine.isBuiltIn)
            XCTAssertFalse(routine.steps.isEmpty, routine.name)
            for step in routine.steps {
                XCTAssertTrue(ids.contains(step.rudimentID), "\(routine.name): \(step.rudimentID)")
                XCTAssertGreaterThan(step.cycles, 0)
            }
        }
        XCTAssertEqual(Set(RoutineLibrary.all.map(\.id)).count, RoutineLibrary.all.count)
    }

    func testDurationScalesWithTempo() throws {
        let routine = try XCTUnwrap(RoutineLibrary.all.first)
        let lookup = { (id: String) in RudimentLibrary.all.first { $0.id == id } }
        let normal = routine.duration(using: lookup)
        XCTAssertEqual(routine.duration(using: lookup, tempoPercent: 50), normal * 2, accuracy: 1e-6)
    }
}

final class ProgressTests: XCTestCase {
    func testLevelCurve() {
        XCTAssertEqual(Leveling.level(for: 0).level, 1)
        XCTAssertEqual(Leveling.level(for: 99).level, 1)
        XCTAssertEqual(Leveling.level(for: 100).level, 2)
        XCTAssertEqual(Leveling.level(for: 300).level, 3)       // 100 + 200
        let mid = Leveling.level(for: 350)
        XCTAssertEqual(mid.progress, 50)
        XCTAssertEqual(mid.needed, 300)
    }

    func testDailyChallengeIsStablePerDayAndVaries() {
        let stats: (String) -> RudimentStats = { _ in RudimentStats() }
        let a = DailyChallenge.forDay("2026-10-19", stats: stats)
        XCTAssertEqual(a, DailyChallenge.forDay("2026-10-19", stats: stats))
        let week = Set((10...16).map { DailyChallenge.forDay("2026-10-\($0)", stats: stats).rudimentID })
        XCTAssertGreaterThan(week.count, 3)
    }

    func testDailyTempoFollowsLadder() throws {
        let day = "2026-10-19"
        let id = DailyChallenge.forDay(day, stats: { _ in RudimentStats() }).rudimentID
        var cleared = RudimentStats()
        cleared.ladderBPM = 130
        XCTAssertEqual(DailyChallenge.forDay(day, stats: { $0 == id ? cleared : RudimentStats() }).bpm, 135)
    }

    func testBadgeConditions() throws {
        var facts = ProgressFacts()
        let streak = try XCTUnwrap(BadgeCatalog.all.first { $0.id == "streak-7" })
        facts.streakDays = 3
        XCTAssertFalse(streak.isEarned(facts))
        XCTAssertEqual(streak.progress(facts), 3.0 / 7, accuracy: 1e-9)
        facts.streakDays = 7
        XCTAssertTrue(streak.isEarned(facts))
        XCTAssertEqual(Set(BadgeCatalog.all.map(\.id)).count, BadgeCatalog.all.count)
    }
}

@MainActor
final class UserLibraryProgressTests: XCTestCase {
    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("rudimo-test-\(UUID().uuidString).json")
    }

    func testPracticeAcrossMidnightIsSplitBetweenTheDays() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let library = UserLibrary(fileURL: url)
        let rudiment = try XCTUnwrap(RudimentLibrary.all.first)
        let midnight = Calendar.current.startOfDay(for: Date())
        library.record(rudimentID: rudiment.id, seconds: 600, bpm: 80, endingAt: midnight.addingTimeInterval(240))
        let yesterday = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: midnight))
        XCTAssertEqual(library.dailySeconds[UserLibrary.dayKey(yesterday)] ?? 0, 360, accuracy: 1e-6)
        XCTAssertEqual(library.dailySeconds[UserLibrary.dayKey(midnight)] ?? 0, 240, accuracy: 1e-6)
    }

    func testDaySplitHandlesADayThatStartsAtOneAM() throws {
        // Chile: clocks jump from 00:00 to 01:00 on 2026-09-06, so that day starts at 01:00.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Santiago"))
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 5, hour: 0)))
        let end = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 6, hour: 3)))
        let split = UserLibrary.splitByDay(seconds: end.timeIntervalSince(start), endingAt: end, calendar: calendar)
        let parts = Dictionary(uniqueKeysWithValues: split.map { ($0.day, $0.seconds) })
        XCTAssertEqual(parts["2026-09-05"] ?? 0, 24 * 3600, accuracy: 1e-6)
        XCTAssertEqual(parts["2026-09-06"] ?? 0, 2 * 3600, accuracy: 1e-6)
        XCTAssertNil(parts["2026-09-04"])
    }

    func testBestBPMUsesHowLongTheTempoWasHeld() throws {
        // A checkpoint can cut a steady tempo into short pieces; the hold time decides, not the piece.
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let library = UserLibrary(fileURL: url)
        let rudiment = try XCTUnwrap(RudimentLibrary.all.first)
        library.record(rudimentID: rudiment.id, seconds: 1.1, bpm: 150, tempoHeldSeconds: 62)
        XCTAssertEqual(library.stats(for: rudiment.id).bestBPM, 150)
    }

    func testMomentaryTempoDoesNotSetTheBestBPM() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let library = UserLibrary(fileURL: url)
        let rudiment = try XCTUnwrap(RudimentLibrary.all.first)
        library.record(rudimentID: rudiment.id, seconds: 60, bpm: 90)
        library.record(rudimentID: rudiment.id, seconds: 0.4, bpm: 200)   // passing through while dragging
        XCTAssertEqual(library.stats(for: rudiment.id).bestBPM, 90)
        XCTAssertEqual(library.stats(for: rudiment.id).practiceSeconds, 60.4, accuracy: 1e-9)
    }

    func testPracticeAndChallengesEarnXPBadgesAndDaily() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let library = UserLibrary(fileURL: url)
        let daily = library.dailyChallenge()
        library.record(rudimentID: daily.rudimentID, seconds: 120, bpm: 80)
        XCTAssertEqual(library.xp, 12)
        XCTAssertNotNil(library.badges["first-steps"])

        var outcome = ChallengeOutcome(bpm: daily.bpm, accuracy: 0.9, stars: 2, score: 1000, maxCombo: 20, counts: [:])
        library.recordChallenge(rudimentID: daily.rudimentID, outcome: &outcome, microphone: true)
        XCTAssertTrue(outcome.completedDaily)
        XCTAssertTrue(library.isTodayDailyDone)
        XCTAssertNotNil(library.badges["first-challenge"])
        XCTAssertNotNil(library.badges["real-pad"])
        // 12 practice + (10 + 2·20 + 18 + 10) challenge + 100 daily
        XCTAssertEqual(library.xp, 12 + 78 + 100)
        XCTAssertTrue(library.celebrations.contains { $0.kind == .daily })

        // Persisted and reloaded.
        let reloaded = UserLibrary(fileURL: url)
        XCTAssertEqual(reloaded.xp, library.xp)
        XCTAssertEqual(reloaded.badges.keys.sorted(), library.badges.keys.sorted())
        XCTAssertTrue(reloaded.isTodayDailyDone)
        XCTAssertTrue(reloaded.celebrations.isEmpty)
    }

    func testChallengeOutcomeCarriesTheXPItEarned() {
        let library = UserLibrary(fileURL: nil)
        library.record(rudimentID: RudimentLibrary.all[0].id, seconds: 120, bpm: 80)
        let daily = library.dailyChallenge()
        var outcome = ChallengeOutcome(bpm: daily.bpm, accuracy: 0.9, stars: 2, score: 1000, maxCombo: 20, counts: [:])
        library.recordChallenge(rudimentID: daily.rudimentID, outcome: &outcome)
        XCTAssertEqual(outcome.xpBefore, 12)
        // 10 + 2·20 + 18 for the run, plus the daily challenge.
        XCTAssertEqual(outcome.xpEarned, 68 + 100)
        XCTAssertEqual(library.xp, outcome.xpBefore + outcome.xpEarned)

        // The result screen shows the level-up itself; the banner for it goes, the others stay.
        XCTAssertTrue(library.celebrations.contains { $0.kind == .level(2) })
        library.dismissLevelCelebrations()
        XCTAssertFalse(library.celebrations.contains { if case .level = $0.kind { true } else { false } })
        XCTAssertTrue(library.celebrations.contains { $0.kind == .daily })
    }

    func testOldFilesLoadAndMigrateXP() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let id = RudimentLibrary.all[0].id
        let old = """
        {"customRudiments":[],"stats":{"\(id)":{"practiceSeconds":600,"favorite":true,"bestStars":3}},
         "dailySeconds":{"2026-10-01":600}}
        """
        try Data(old.utf8).write(to: url)
        let library = UserLibrary(fileURL: url)
        XCTAssertTrue(library.stats(for: id).favorite)
        XCTAssertEqual(library.xp, 60 + 3 * 20)
        XCTAssertNotNil(library.badges["three-stars"])
        XCTAssertTrue(library.customRoutines.isEmpty)
    }

    func testRoutineCompletionAndCustomRoutines() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let library = UserLibrary(fileURL: url)
        let routine = Routine(id: "custom.x", name: "Mine",
                              steps: [RoutineStep(rudimentID: RudimentLibrary.all[0].id, cycles: 2, bpm: 90)])
        library.saveRoutine(routine)
        XCTAssertEqual(library.routine(id: "custom.x")?.name, "Mine")
        for _ in 0..<5 { library.recordRoutineCompleted(routine) }
        XCTAssertNotNil(library.badges["routine"])
        XCTAssertEqual(UserLibrary(fileURL: url).customRoutines.count, 1)
    }
}

@MainActor
final class LibraryRecoveryTests: XCTestCase {
    func testOneBadRecordDoesNotEmptyTheCollectionAndBacksUp() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rudimo-recovery-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("userdata.json")
        let good = Rudiment(id: "custom.good", number: nil, name: "Good", category: .custom, beats: 1,
                            strokes: [Stroke(tick: 0, hand: .right)])
        let goodJSON = String(data: try JSONEncoder().encode(good), encoding: .utf8)!
        let id = RudimentLibrary.all[0].id
        let file = """
        {"customRudiments":[\(goodJSON), {"id":"custom.bad","name":42}],
         "stats":{"\(id)":{"practiceSeconds":30,"favorite":true}, "broken":{"practiceSeconds":"x"}},
         "dailySeconds":{"2026-10-01":30}}
        """
        try Data(file.utf8).write(to: url)
        let library = UserLibrary(fileURL: url)
        XCTAssertEqual(library.customRudiments.map(\.id), ["custom.good"])
        XCTAssertTrue(library.stats(for: id).favorite)
        let backups = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains("unreadable") }
        XCTAssertEqual(backups.count, 1)
    }

    func testMalformedContainerFallsBackToBackup() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rudimo-recovery-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("userdata.json")
        try Data(#"{"customRudiments":"not a list"}"#.utf8).write(to: url)
        _ = UserLibrary(fileURL: url)
        let backups = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains("unreadable") }
        XCTAssertEqual(backups.count, 1)
    }

    func testMissingRoutineSteps() {
        let routine = Routine(id: "custom.r", name: "R", steps: [
            RoutineStep(rudimentID: RudimentLibrary.all[0].id, cycles: 1, bpm: 80),
            RoutineStep(rudimentID: "custom.deleted", cycles: 1, bpm: 80),
        ])
        XCTAssertEqual(routine.missingSteps { id in RudimentLibrary.all.first { $0.id == id } }, [1])
    }
}

final class AdaptiveClusterTests: XCTestCase {
    func testShortClusterGapSeparatesFast32nds() {
        let rate = 48_000.0
        // 32nds at 240 BPM are 31 ms apart: the default 36 ms window merges pairs of them;
        // a window derived from the tempo (0.45 × 31 ms ≈ 14 ms) keeps every hit separate.
        let spacing = 60.0 / 240 / 8
        var signal = [Float](repeating: 0, count: Int(2 * rate))
        var state: UInt32 = 7
        for n in 0..<16 {
            let start = Int((0.5 + Double(n) * spacing) * rate)
            for i in 0..<Int(0.03 * rate) where start + i < signal.count {
                state = state &* 1_664_525 &+ 1_013_904_223
                signal[start + i] += Float(Int32(bitPattern: state)) / Float(Int32.max) * 0.5 * Float(exp(-Double(i) / rate / 0.006))
            }
        }
        var fixed = OnsetDetector(sampleRate: rate)
        var adaptive = OnsetDetector(sampleRate: rate)
        adaptive.clusterGapSeconds = 0.45 * spacing
        XCTAssertLessThan(fixed.process(signal).count, 16)
        XCTAssertEqual(adaptive.process(signal).count, 16)
    }
}

final class TimingAnalysisTests: XCTestCase {
    func testAnalysisSummarisesOffsetsHandsAndWeakStroke() {
        var taps: [ScoreKeeper.TapRecord] = []
        for cycle in 0..<6 {
            _ = cycle
            taps.append(.init(hand: .right, strokeIndex: 0, offsetMs: 5, points: 1))
            taps.append(.init(hand: .left, strokeIndex: 1, offsetMs: -20, points: 1))
            taps.append(.init(hand: .right, strokeIndex: 2, offsetMs: 60, points: 0.4))   // consistently late
            taps.append(.init(hand: .left, strokeIndex: 3, offsetMs: nil, points: 0))     // missed
        }
        let analysis = TimingAnalysis(taps: taps, strokeCount: 4)
        XCTAssertEqual(analysis.meanMs, (5 - 20 + 60) / 3, accuracy: 1e-9)
        XCTAssertEqual(analysis.late, 6)
        XCTAssertEqual(analysis.onTime, 12)
        XCTAssertEqual(analysis.hands[.left]?.meanMs ?? 0, -20, accuracy: 1e-9)
        XCTAssertEqual(analysis.hands[.right]?.count, 12)
        XCTAssertEqual(analysis.weakestStroke, 3)
        XCTAssertEqual(analysis.histogram.map(\.count).reduce(0, +), 18)
    }

    func testScoreKeeperRecordsTapsForAnalysis() {
        var keeper = ScoreKeeper(sampleRate: 1000)
        keeper.add([ExpectedNote(time: 1000, hand: .right, accent: false, strokeIndex: 0, cycle: 0),
                    ExpectedNote(time: 1500, hand: .left, accent: false, strokeIndex: 1, cycle: 0)])
        _ = keeper.tap(hand: .right, at: 1010)
        _ = keeper.expire(before: 10_000)
        XCTAssertEqual(keeper.taps.map(\.strokeIndex), [0, 1])
        XCTAssertEqual(keeper.taps[0].offsetMs ?? 0, 10, accuracy: 1e-9)
        XCTAssertNil(keeper.taps[1].offsetMs)
    }
}

final class BeatRhythmTests: XCTestCase {
    private func slots(_ offsets: [Int], beat: Int = 0) -> BeatSlots {
        BeatSlots(beat: beat, strokes: offsets.enumerated().map { (index: $0.offset, offset: $0.element) })
    }

    func testStickingCountsEachBeatOnItsGrid() {
        let sixteenths = slots([0, 6, 12, 18])
        XCTAssertEqual(sixteenths.count, 4)
        XCTAssertEqual(sixteenths.counts, ["1", "e", "&", "a"])
        XCTAssertEqual(sixteenths.strokes, [0, 1, 2, 3])
        XCTAssertTrue(sixteenths.tuplets.isEmpty)

        // A missing sixteenth leaves an empty slot instead of closing up the gap.
        let withRest = slots([0, 12, 18], beat: 2)
        XCTAssertEqual(withRest.counts, ["3", "e", "&", "a"])
        XCTAssertEqual(withRest.strokes, [0, nil, 1, 2])

        let triplets = slots([0, 8, 16])
        XCTAssertEqual(triplets.counts, ["1", "&", "a"])
        XCTAssertEqual(triplets.tuplets, [BeatSlots.Tuplet(slots: 0...2, label: "3")])

        // Single Stroke Four: a sixteenth-note triplet, then an eighth.
        let four = slots([0, 4, 8, 12])
        XCTAssertEqual(four.count, 6)
        XCTAssertEqual(four.strokes, [0, 1, 2, 3, nil, nil])
        XCTAssertEqual(four.counts, ["1", "", "", "&", "", ""])
        XCTAssertEqual(four.tuplets, [BeatSlots.Tuplet(slots: 0...2, label: "3")])

        let tripleStroke = slots([0, 4, 8, 12, 16, 20])
        XCTAssertEqual(tripleStroke.tuplets, [BeatSlots.Tuplet(slots: 0...2, label: "3"),
                                              BeatSlots.Tuplet(slots: 3...5, label: "3")])

        XCTAssertEqual(slots([0, 12]).counts, ["1", "&"])
        XCTAssertEqual(slots([0, 3, 6, 9, 12]).counts, ["1", "", "e", "", "&", "", "a", ""])

        // An eighth-note triplet missing its middle note keeps the triplet grid and bracket.
        let sparse = slots([0, 16])
        XCTAssertEqual(sparse.strokes, [0, nil, 1])
        XCTAssertEqual(sparse.tuplets, [BeatSlots.Tuplet(slots: 0...2, label: "3")])

        // A sixteenth-note triplet, then two sixteenths: 12 slots, the bracket over the first half only.
        let mixed = slots([0, 4, 8, 12, 18])
        XCTAssertEqual(mixed.count, 12)
        XCTAssertEqual(mixed.counts, ["1", "", "", "e", "", "", "&", "", "", "a", "", ""])
        XCTAssertEqual(mixed.strokes, [0, nil, 1, nil, 2, nil, 3, nil, nil, 4, nil, nil])
        XCTAssertEqual(mixed.tuplets, [BeatSlots.Tuplet(slots: 0...5, label: "3")])

        // Triplet against thirty-seconds needs every tick.
        let fine = slots([0, 3, 8])
        XCTAssertEqual(fine.count, 24)
        XCTAssertEqual(fine.counts[0], "1")
        XCTAssertEqual(fine.counts[6], "e")
        XCTAssertEqual(fine.counts[12], "&")
        XCTAssertEqual(fine.counts[18], "a")
        XCTAssertEqual(fine.counts.filter { !$0.isEmpty }.count, 4)
        let empty = slots([], beat: 1)
        XCTAssertEqual(empty.count, 1)
        XCTAssertEqual(empty.strokes, [nil])
        XCTAssertEqual(empty.counts, ["2"])
    }

    func testEveryBuiltInStrokeGetsItsOwnSlot() {
        for rudiment in RudimentLibrary.all {
            var placed = 0
            for beat in 0..<rudiment.beats {
                let start = beat * Timing.ticksPerBeat
                let strokes = rudiment.strokes.enumerated()
                    .filter { $0.element.tick >= start && $0.element.tick < start + Timing.ticksPerBeat }
                    .map { (index: $0.offset, offset: $0.element.tick - start) }
                let slots = BeatSlots(beat: beat, strokes: strokes)
                XCTAssertEqual(Set(slots.strokes.compactMap { $0 }), Set(strokes.map(\.index)), rudiment.name)
                XCTAssertTrue(slots.tuplets.allSatisfy { $0.slots.upperBound < slots.count }, rudiment.name)
                XCTAssertLessThanOrEqual(slots.count, 12, rudiment.name)   // keeps the beat readable
                placed += slots.strokes.compactMap { $0 }.count
            }
            XCTAssertEqual(placed, rudiment.strokes.count, rudiment.name)
        }
    }

    func testGridsAndBeams() {
        let sixteenths = BeatRhythm(offsets: [0, 6, 12, 18])
        XCTAssertTrue(sixteenths.tuplets.isEmpty)
        XCTAssertEqual((0..<4).map(sixteenths.beams(at:)), [2, 2, 2, 2])

        let triplets = BeatRhythm(offsets: [0, 8, 16])
        XCTAssertEqual(triplets.tuplets, [BeatRhythm.TupletGroup(notes: 0..<3, label: "3")])
        XCTAssertEqual((0..<3).map(triplets.beams(at:)), [1, 1, 1])

        let fiveStroke = BeatRhythm(offsets: [0, 3, 6, 9, 12])   // four 32nds + an eighth
        XCTAssertEqual((0..<5).map(fiveStroke.beams(at:)), [3, 3, 3, 3, 1])

        // Single Stroke Four: a 16th-note triplet, then a plain eighth.
        let stroke4 = BeatRhythm(offsets: [0, 4, 8, 12])
        XCTAssertEqual(stroke4.tuplets, [BeatRhythm.TupletGroup(notes: 0..<3, label: "3")])
        XCTAssertEqual((0..<4).map(stroke4.beams(at:)), [2, 2, 2, 1])
        XCTAssertFalse(stroke4.isDotted(at: 3))

        // Single Dragadiddle: 32nd diddle, then a dotted sixteenth (two beams, dotted).
        let dragadiddle = BeatRhythm(offsets: [0, 3, 6, 12, 18])
        XCTAssertEqual(dragadiddle.beams(at: 1), 3)
        XCTAssertEqual(dragadiddle.durations[1], 3)
        let dotted16 = BeatRhythm(offsets: [0, 9, 12])
        XCTAssertEqual(dotted16.beams(at: 0), 2)
        XCTAssertTrue(dotted16.isDotted(at: 0))

        // Sextuplets read as two 16th-note triplets.
        let sextuplets = BeatRhythm(offsets: [0, 4, 8, 12, 16, 20])
        XCTAssertEqual(sextuplets.tuplets.map(\.label), ["3", "3"])

        // Leading rests have their exact value.
        XCTAssertEqual(BeatRhythm(offsets: [6, 12]).leadingRest, 6)
        XCTAssertEqual(BeatRhythm.beams(forWritten: 6), 2)

        let quarter = BeatRhythm(offsets: [0])
        XCTAssertTrue(quarter.tuplets.isEmpty)
        XCTAssertEqual(quarter.beams(at: 0), 0)
    }
}

@MainActor
final class ReminderAndHistoryTests: XCTestCase {
    private func library() -> (UserLibrary, URL) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rudimo-rem-\(UUID().uuidString).json")
        return (UserLibrary(fileURL: url), url)
    }

    func testRemindersSkipTodayAfterPractice() throws {
        let (lib, url) = library()
        defer { try? FileManager.default.removeItem(at: url) }
        var settings = PracticeSettings()
        settings.reminderEnabled = true
        settings.reminderHour = 23
        settings.reminderMinute = 59
        let morning = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date())!
        XCTAssertEqual(PracticeReminder.plannedRequests(settings: settings, library: lib, now: morning).count,
                       PracticeReminder.daysAhead)
        lib.record(rudimentID: RudimentLibrary.all[0].id, seconds: 120, bpm: 80)
        let planned = PracticeReminder.plannedRequests(settings: settings, library: lib, now: morning)
        XCTAssertEqual(planned.count, PracticeReminder.daysAhead - 1)
        XCTAssertFalse(planned.contains { $0.identifier.hasSuffix(UserLibrary.dayKey(Date())) })
        settings.reminderEnabled = false
        XCTAssertTrue(PracticeReminder.plannedRequests(settings: settings, library: lib, now: morning).isEmpty)
    }

    func testChallengeHistoryIsStoredAndCapped() throws {
        let (lib, url) = library()
        defer { try? FileManager.default.removeItem(at: url) }
        let id = RudimentLibrary.all[0].id
        for i in 0..<(UserLibrary.historyLimit + 5) {
            var outcome = ChallengeOutcome(bpm: 80 + i, accuracy: 0.8, stars: 1, score: 100, maxCombo: 5, counts: [:])
            lib.recordChallenge(rudimentID: id, outcome: &outcome)
        }
        XCTAssertEqual(lib.challengeHistory[id]?.count, UserLibrary.historyLimit)
        XCTAssertEqual(lib.challengeHistory[id]?.last?.bpm, 80 + UserLibrary.historyLimit + 4)
        XCTAssertEqual(UserLibrary(fileURL: url).challengeHistory[id]?.count, UserLibrary.historyLimit)
    }
}

final class PreviewAndControllerLogicTests: XCTestCase {
    private let rate = 48_000.0

    private func makeCore(_ patterns: [Rudiment], bpm: Double = 240) -> SequencerCore {
        var core = SequencerCore(sampleRate: rate, samples: SoundBank.makeSamples(sampleRate: rate, metronome: .click))
        core.patterns = patterns.map(SequencerPattern.init)
        core.countInBeats = 0
        core.bpm = bpm
        return core
    }

    /// Renders `seconds` and returns every bar generated meanwhile, in order.
    private func bars(_ core: inout SequencerCore, seconds: Double) -> [BarInfo] {
        var seen: [Int64: BarInfo] = [:]
        var left = [Float](repeating: 0, count: 256)
        var right = left
        for _ in 0..<Int(seconds * rate / 256) {
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    core.render(frames: 256, left: l.baseAddress!, right: r.baseAddress!)
                }
            }
            let snap = core.snapshot()
            for bar in [snap.bar].compactMap({ $0 }) + snap.upcomingBars { seen[bar.startSample] = bar }
        }
        return seen.values.sorted { $0.startSample < $1.startSample }
    }

    /// Takes a preview at the current playhead, plays on, and checks the preview against what played.
    private func assertPreviewMatches(_ core: inout SequencerCore, count: Int = 8, minimum: Int,
                                      file: StaticString = #filePath, line: UInt = #line) throws {
        let snap = core.snapshot()
        let heard = try XCTUnwrap(snap.bar, file: file, line: line)
        let preview = heard.upcomingCycles(generated: snap.upcomingBars, config: core.config, routine: core.routine,
                                           patternCount: core.patterns.count, count: count)
        // The bars known at preview time may already be gone from the window once playback moves on.
        var byStart: [Int64: BarInfo] = [:]
        for bar in [heard] + snap.upcomingBars + bars(&core, seconds: 30) { byStart[bar.startSample] = bar }
        let played = byStart.values.sorted { $0.startSample < $1.startSample }
            .filter { $0.startSample >= heard.startSample && !$0.isCountIn }
        let actual = played.prefix(preview.count).map {
            UpcomingCycle(cycle: $0.cycle, generation: $0.generation, patternIndex: $0.patternIndex, flipped: $0.flipped, isGap: $0.isGap)
        }
        XCTAssertGreaterThanOrEqual(preview.count, minimum, file: file, line: line)
        XCTAssertEqual(preview, Array(actual), file: file, line: line)
    }

    private func rudiments(_ count: Int) -> [Rudiment] { Array(RudimentLibrary.all.prefix(count)) }

    func testPreviewFollowsAutoFlipChangedMidRun() throws {
        var core = makeCore(rudiments(1))
        core.config.autoFlipEvery = 3
        core.start()
        _ = bars(&core, seconds: 2.1)
        // The old preview used `cycle % autoFlip` and drifted from the core's flip counter here.
        core.config.autoFlipEvery = 2
        _ = bars(&core, seconds: 0.05)
        try assertPreviewMatches(&core, minimum: 8)
    }

    func testPreviewFollowsRoutineAndGapClick() throws {
        var core = makeCore(rudiments(2))
        core.config.gapPlayCycles = 2
        core.config.gapMuteCycles = 1
        core.routine = [RoutineStepPlan(patternIndex: 0, cycles: 3, bpm: 0), RoutineStepPlan(patternIndex: 1, cycles: 4, bpm: 0)]
        core.start()
        _ = bars(&core, seconds: 1.2)
        try assertPreviewMatches(&core, minimum: 4)
    }

    func testPreviewEndsWithALimitedRun() throws {
        var core = makeCore(rudiments(1))
        core.config.stopAfterCycles = 5
        core.start()
        _ = bars(&core, seconds: 0.5)
        let snap = core.snapshot()
        let heard = try XCTUnwrap(snap.bar)
        let preview = heard.upcomingCycles(generated: snap.upcomingBars, config: core.config, routine: [],
                                           patternCount: 1, count: 10)
        XCTAssertEqual(preview.count, 5 - heard.cycle)
    }

    func testRandomPreviewWithOnePatternDoesNotStop() throws {
        var core = makeCore(rudiments(1))
        core.config.randomEvery = 2
        core.start()
        _ = bars(&core, seconds: 0.5)
        try assertPreviewMatches(&core, minimum: 8)
    }

    func testRandomPreviewStopsWhereTheSequenceIsUnknown() throws {
        var core = makeCore(rudiments(3))
        core.config.randomEvery = 1
        core.start(seed: 7)
        _ = bars(&core, seconds: 0.5)
        try assertPreviewMatches(&core, minimum: 1)
    }

    func testPreviewSwitchesToAPoolSentAfterTheNewestBar() throws {
        let all = rudiments(2)
        var core = makeCore([all[0]])
        core.start()
        _ = bars(&core, seconds: 0.6)
        let snap = core.snapshot()
        let heard = try XCTUnwrap(snap.bar)
        // What `setPatterns` does on the audio thread when the selection changes to all[1].
        core.patterns = [all[1], all[0]].map(SequencerPattern.init)
        core.patternIndex = 0
        core.generation = 1
        let preview = heard.upcomingCycles(generated: snap.upcomingBars, config: core.config, routine: [],
                                           patternCount: 1,
                                           pending: PendingPool(generation: 1, patternIndex: 0, patternCount: 2), count: 6)
        var byStart: [Int64: BarInfo] = [:]
        for bar in [heard] + snap.upcomingBars + bars(&core, seconds: 10) { byStart[bar.startSample] = bar }
        let actual = byStart.values.sorted { $0.startSample < $1.startSample }
            .filter { $0.startSample >= heard.startSample }.prefix(preview.count)
            .map { UpcomingCycle(cycle: $0.cycle, generation: $0.generation, patternIndex: $0.patternIndex, flipped: $0.flipped, isGap: $0.isGap) }
        XCTAssertEqual(preview.count, 6)
        XCTAssertEqual(preview, Array(actual))
        XCTAssertEqual(preview.last?.generation, 1)
    }

    func testDuringTheCountInThePreviewStartsWithTheFirstCycle() throws {
        var core = makeCore(rudiments(1), bpm: 60)
        core.config.countInBeats = 4
        core.config.autoFlipEvery = 1
        core.start()
        _ = bars(&core, seconds: 0.4)
        let snap = core.snapshot()
        let heard = try XCTUnwrap(snap.bar)
        XCTAssertTrue(heard.isCountIn)
        let preview = heard.upcomingCycles(generated: snap.upcomingBars, config: core.config, routine: [],
                                           patternCount: 1, count: 3)
        XCTAssertEqual(preview.map(\.flipped), [false, true, false])
    }

    func testDisplayedPlayheadHoldsAtTheCurrentNote() throws {
        let rudiment = Rudiment(id: "t", number: nil, name: "T", category: .custom, beats: 2,
                                strokes: [Stroke(tick: 0, hand: .right), Stroke(tick: 12, hand: .left)])
        var snap = PlaybackSnapshot()
        snap.bar = BarInfo(startSample: 0, samplesPerTick: 1, ticks: 48, patternIndex: 0, generation: 0,
                           flipped: false, bpm: 80, isCountIn: false, cycle: 0)
        snap.tick = 7.3
        XCTAssertEqual(snap.heldAtNote(of: rudiment).tick, 0)
        snap.tick = 13.9
        XCTAssertEqual(snap.heldAtNote(of: rudiment).tick, 12)
        snap.tick = 30.5   // The second beat has no stroke: hold at its start.
        XCTAssertEqual(snap.heldAtNote(of: rudiment).tick, 24)
        snap.bar?.isCountIn = true
        snap.tick = 13.9
        XCTAssertEqual(snap.heldAtNote(of: rudiment).tick, 0)
        // Every position within one note shows the same, so the screen isn't invalidated meanwhile.
        snap.bar?.isCountIn = false
        let held = (12..<24).map { tick -> PlaybackSnapshot in
            snap.tick = Double(tick) + 0.5
            return snap.heldAtNote(of: rudiment)
        }
        XCTAssertEqual(Set(held.map(\.tick)), [12])
    }

    func testPracticeSegmentsSplitAtCheckpointsAndKeepTheTempoHold() {
        var clock = Date(timeIntervalSince1970: 1_000)
        var segments = PracticeSegments(now: { clock })
        segments.beginSession()
        segments.begin(rudimentID: "a", bpm: 100)
        clock += 60
        let first = segments.checkpoint()
        XCTAssertEqual(first, .init(rudimentID: "a", seconds: 60, bpm: 100, tempoHeldSeconds: 60))
        clock += 30
        XCTAssertEqual(segments.sessionSeconds, 90)
        let second = segments.end()
        XCTAssertEqual(second, .init(rudimentID: "a", seconds: 30, bpm: 100, tempoHeldSeconds: 90))
        XCTAssertNil(segments.end())
        segments.begin(rudimentID: "b", bpm: 120)
        clock += 10
        XCTAssertEqual(segments.end()?.tempoHeldSeconds, 10)   // A new segment restarts the tempo hold.
        XCTAssertEqual(segments.sessionSeconds, 100)
        segments.beginSession()
        XCTAssertEqual(segments.sessionSeconds, 0)
    }

    func testPatternPlanForRoutinesRandomAndGames() throws {
        let all = RudimentLibrary.all
        let lookup: (String) -> Rudiment? = { id in all.first { $0.id == id } }
        let routine = Routine(id: "r", name: "R", steps: [
            RoutineStep(rudimentID: all[0].id, cycles: 2, bpm: 100),
            RoutineStep(rudimentID: all[1].id, cycles: 0, bpm: 120),
            RoutineStep(rudimentID: all[0].id, cycles: 1, bpm: 140),
        ])
        let plan = PatternPlan.make(gameMode: nil, routine: routine, random: true, randomPool: all, selected: all[3],
                                    currentID: nil, scaledBPM: { $0 / 2 }, rudiment: lookup, randomIndex: { _ in 0 })
        XCTAssertEqual(plan.pool.map(\.id), [all[0].id, all[1].id])
        XCTAssertEqual(plan.routine, [RoutineStepPlan(patternIndex: 0, cycles: 2, bpm: 50),
                                      RoutineStepPlan(patternIndex: 1, cycles: 1, bpm: 60),
                                      RoutineStepPlan(patternIndex: 0, cycles: 1, bpm: 70)])

        let random = PatternPlan.make(gameMode: nil, routine: nil, random: true, randomPool: Array(all.prefix(5)),
                                      selected: all[0], currentID: all[3].id, scaledBPM: { $0 }, rudiment: lookup,
                                      randomIndex: { _ in XCTFail("keeps the current rudiment"); return 0 })
        XCTAssertEqual(random.index, 3)

        let calibration = PatternPlan.make(gameMode: .calibration, routine: routine, random: true, randomPool: all,
                                           selected: all[0], currentID: nil, scaledBPM: { $0 }, rudiment: lookup,
                                           randomIndex: { _ in 0 })
        XCTAssertEqual(calibration.pool, [PatternPlan.calibrationClick])
        XCTAssertTrue(calibration.routine.isEmpty)

        let challenge = PatternPlan.make(gameMode: .challenge, routine: nil, random: true, randomPool: all,
                                         selected: all[2], currentID: nil, scaledBPM: { $0 }, rudiment: lookup,
                                         randomIndex: { _ in 0 })
        XCTAssertEqual(challenge.pool.map(\.id), [all[2].id])
    }

    @MainActor
    func testUnreadableLibraryFileIsNotOverwritten() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rudimo-locked-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("userdata.json")
        let original = Data(#"{"dailySeconds":{"2026-10-01":1234}}"#.utf8)
        try original.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path) }
        XCTAssertThrowsError(try Data(contentsOf: url), "precondition: the file must be unreadable")

        let library = UserLibrary(fileURL: url)
        library.record(rudimentID: RudimentLibrary.all[0].id, seconds: 60, bpm: 100)
        library.waitForPendingWrites()

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    /// `fileExists` says false for a file in a folder that can't be read; that must not look like a
    /// first launch.
    @MainActor
    func testUnreadableFolderBlocksSavesButAMissingFileDoesNot() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rudimo-locked-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
            try? FileManager.default.removeItem(at: dir)
        }
        XCTAssertFalse(UserLibrary(fileURL: dir.appendingPathComponent("missing.json")).savesBlocked)
        let url = dir.appendingPathComponent("userdata.json")
        try Data(#"{"dailySeconds":{"2026-10-01":1234}}"#.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: dir.path)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "precondition: the folder hides the file")
        XCTAssertTrue(UserLibrary(fileURL: url).savesBlocked)
    }

    /// A prewarmed launch can find the file still protected; it is read again once the app is active.
    @MainActor
    func testBlockedLibraryLoadsWhenTheFileBecomesReadable() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rudimo-locked-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("userdata.json")
        try Data(#"{"dailySeconds":{"2026-10-01":1234}}"#.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        let untouched = UserLibrary(fileURL: url)
        let changed = UserLibrary(fileURL: url)
        XCTAssertTrue(untouched.savesBlocked)
        changed.record(rudimentID: RudimentLibrary.all[0].id, seconds: 60, bpm: 100)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)

        untouched.retryLoadIfBlocked()
        XCTAssertFalse(untouched.savesBlocked)
        XCTAssertFalse(untouched.showsUnreadableDataWarning)
        XCTAssertEqual(untouched.dailySeconds["2026-10-01"], 1234)

        // Loading now would silently drop the minute recorded meanwhile: keep blocking and say so.
        changed.retryLoadIfBlocked()
        XCTAssertTrue(changed.savesBlocked)
        XCTAssertTrue(changed.showsUnreadableDataWarning)
    }
}

final class GameSessionTests: XCTestCase {
    private func note(_ seconds: Double, _ hand: Hand, cycle: Int = 0, stroke: Int = 0) -> ExpectedNote {
        ExpectedNote(time: Int64(seconds * 1000), hand: hand, accent: false, strokeIndex: stroke, cycle: cycle)
    }

    private func session(_ mode: GameMode = .challenge, input: ChallengeInput = .touch) -> GameSession {
        GameSession(mode: mode, input: input, sampleRate: 1000, rudiment: RudimentLibrary.all[0], bpm: 100)
    }

    func testHitsUpdateTheHUDAndTheJudgedNotes() {
        var game = session()
        game.add([note(1.0, .right, stroke: 0), note(1.5, .left, stroke: 1), note(2.0, .right, cycle: 1, stroke: 0)])
        let first = game.hit(hand: .right, atSample: 1005, hostTime: 10)
        XCTAssertEqual(first?.grade, .perfect)
        XCTAssertEqual(game.hud.combo, 1)
        XCTAssertEqual(game.hud.judgmentSerial, 1)
        XCTAssertEqual(game.hud.lastJudgment?.grade, .perfect)
        XCTAssertNil(game.hit(hand: .left, atSample: 3500, hostTime: 10.1))   // stray: no judgment
        game.expire(before: 10_000, hostTime: 10.2)
        XCTAssertEqual(game.judgedNotes, [NoteKey(cycle: 0, strokeIndex: 0): .perfect,
                                          NoteKey(cycle: 0, strokeIndex: 1): .miss,
                                          NoteKey(cycle: 1, strokeIndex: 0): .miss])
        XCTAssertEqual(game.hud.combo, 0)
        XCTAssertFalse(game.hasPendingNotes)
    }

    func testRecentJudgmentsFadeOut() {
        var game = session()
        game.add([note(1.0, .right), note(2.0, .right, stroke: 1)])
        game.hit(hand: .right, atSample: 1000, hostTime: 5)
        XCTAssertEqual(game.recentJudgments.count, 1)
        game.hit(hand: .right, atSample: 2000, hostTime: 5 + GameSession.effectSeconds + 0.01)
        XCTAssertEqual(game.recentJudgments.map(\.hostTime), [5 + GameSession.effectSeconds + 0.01])
    }

    func testComboReachesFeverAtTheTopMultiplier() {
        var game = session()
        let notes = (0..<40).map { note(1 + Double($0) * 0.5, .right, stroke: $0) }
        game.add(notes)
        for (index, n) in notes.enumerated() {
            game.hit(hand: .right, atSample: Double(n.time), hostTime: Double(index))
            XCTAssertEqual(game.hud.isFever, index + 1 >= 30, "combo \(index + 1)")
        }
        XCTAssertEqual(game.hud.multiplier, ScoreKeeper.maxMultiplier)
        // 9 notes at x1, 10 at x2, 10 at x3, 11 at x4, all Perfect (100).
        XCTAssertEqual(game.hud.score, 100 * (9 * 1 + 10 * 2 + 10 * 3 + 11 * 4))
    }

    func testMicrophoneHitsCountWithoutHands() {
        var game = session(input: .microphone)
        game.add([note(1.0, .left)])
        XCTAssertEqual(game.hit(hand: nil, atSample: 1000, hostTime: 0)?.grade, .perfect)
        XCTAssertEqual(game.hud.micHits, 1)
    }

    func testResultsForChallengeAndCalibration() {
        var game = session()
        game.add([note(1.0, .right), note(2.0, .left, stroke: 1)])
        game.hit(hand: .right, atSample: 1000, hostTime: 0)
        guard case .challenge(let outcome) = game.result(minimumCalibrationTaps: 8) else { return XCTFail() }
        XCTAssertEqual(outcome.counts[.perfect], 1)
        XCTAssertEqual(outcome.counts[.miss], 1)   // Still pending at the end: missed.
        XCTAssertEqual(outcome.bpm, 100)
        XCTAssertEqual(outcome.rudimentID, RudimentLibrary.all[0].id)
        XCTAssertEqual(outcome.rank, .d)

        var calibration = session(.calibration)
        calibration.add((0..<4).map { note(1 + Double($0), .right, stroke: $0) })
        for i in 0..<3 { calibration.hit(hand: .right, atSample: Double(1000 + i * 1000 + 40), hostTime: 0) }
        XCTAssertEqual(calibration.result(minimumCalibrationTaps: 4), .calibration(nil))
        XCTAssertEqual(calibration.result(minimumCalibrationTaps: 3), .calibration(40))
        // Calibration misses are just untapped clicks: they don't touch the HUD.
        calibration.expire(before: 100_000, hostTime: 0)
        XCTAssertTrue(calibration.recentJudgments.allSatisfy { $0.judgment.grade != .miss })
    }

    func testFullComboAndAllPerfect() {
        var outcome = ChallengeOutcome(bpm: 80, accuracy: 1, stars: 3, score: 0, maxCombo: 3, counts: [.perfect: 3])
        XCTAssertTrue(outcome.isFullCombo)
        XCTAssertTrue(outcome.isAllPerfect)
        outcome.counts = [.perfect: 2, .good: 1]
        XCTAssertTrue(outcome.isFullCombo)
        XCTAssertFalse(outcome.isAllPerfect)
        outcome.maxCombo = 2
        XCTAssertFalse(outcome.isFullCombo)
        XCTAssertFalse(ChallengeOutcome(bpm: 80, accuracy: 0, stars: 0, score: 0, maxCombo: 0, counts: [:]).isFullCombo)

        // Played runs: a stray tap between two Perfects breaks the full combo.
        var clean = session()
        clean.add([note(1.0, .right), note(2.0, .left, stroke: 1)])
        clean.hit(hand: .right, atSample: 1000, hostTime: 0)
        clean.hit(hand: .left, atSample: 2000, hostTime: 0)
        guard case .challenge(let perfect) = clean.result(minimumCalibrationTaps: 8) else { return XCTFail() }
        XCTAssertTrue(perfect.isAllPerfect)

        var stray = session()
        stray.add([note(1.0, .right), note(2.0, .left, stroke: 1)])
        stray.hit(hand: .right, atSample: 1000, hostTime: 0)
        stray.hit(hand: .right, atSample: 1500, hostTime: 0)
        stray.hit(hand: .left, atSample: 2000, hostTime: 0)
        guard case .challenge(let broken) = stray.result(minimumCalibrationTaps: 8) else { return XCTFail() }
        XCTAssertEqual(broken.counts[.perfect], 2)
        XCTAssertFalse(broken.isFullCombo)

        // A stray after the last note costs accuracy too, so it is no full combo either.
        var late = session()
        late.add([note(1.0, .right), note(2.0, .left, stroke: 1)])
        late.hit(hand: .right, atSample: 1000, hostTime: 0)
        late.hit(hand: .left, atSample: 2000, hostTime: 0)
        late.hit(hand: .left, atSample: 2600, hostTime: 0)
        guard case .challenge(let afterEnd) = late.result(minimumCalibrationTaps: 8) else { return XCTFail() }
        XCTAssertEqual(afterEnd.maxCombo, 2)
        XCTAssertEqual(afterEnd.penalizedStrays, 1)
        XCTAssertFalse(afterEnd.isFullCombo)
        XCTAssertFalse(afterEnd.isAllPerfect)
    }

    func testRankFollowsAccuracy() {
        XCTAssertEqual(ChallengeRank(accuracy: 0.98), .s)
        XCTAssertEqual(ChallengeRank(accuracy: ScoreKeeper.ladderPassAccuracy), .a)
        XCTAssertEqual(ChallengeRank(accuracy: 0.85), .b)
        XCTAssertEqual(ChallengeRank(accuracy: 0.7), .c)
        XCTAssertEqual(ChallengeRank(accuracy: 0.2), .d)
    }

    @MainActor
    func testBestScoresFromOlderScoringRulesAreReplaced() {
        let library = UserLibrary(fileURL: nil)
        let id = RudimentLibrary.all[0].id
        var first = ChallengeOutcome(bpm: 80, accuracy: 0.5, stars: 0, score: 500, maxCombo: 3, counts: [:])
        library.recordChallenge(rudimentID: id, outcome: &first)
        XCTAssertTrue(first.newBestScore)
        XCTAssertEqual(library.stats(for: id).currentBestScore, 500)
        var lower = ChallengeOutcome(bpm: 80, accuracy: 0.5, stars: 0, score: 400, maxCombo: 3, counts: [:])
        library.recordChallenge(rudimentID: id, outcome: &lower)
        XCTAssertFalse(lower.newBestScore)

        var stats = RudimentStats()
        stats.bestScore = 99_999   // Made under the old x11 multiplier.
        XCTAssertNil(stats.currentBestScore)
    }
}

final class HighwaySpeedTests: XCTestCase {
    func testNotesFallEquallyFastAtEveryTempo() {
        // The visible time stays the same, so faster tempos show more beats.
        XCTAssertEqual(HighwaySpeed.normal.lookaheadBeats(bpm: 120), 1.8, accuracy: 1e-9)
        XCTAssertEqual(HighwaySpeed.normal.lookaheadBeats(bpm: 200), 3.0, accuracy: 1e-9)
        XCTAssertEqual(HighwaySpeed.slow.lookaheadBeats(bpm: 90), 2.1, accuracy: 1e-9)
        XCTAssertEqual(HighwaySpeed.fast.lookaheadBeats(bpm: 120), 1.2, accuracy: 1e-9)
        XCTAssertEqual(HighwaySpeed.fast.lookaheadBeats(bpm: 60), 0.6, accuracy: 1e-9)
        // Bounded to what the highway can draw.
        XCTAssertEqual(HighwaySpeed.fast.lookaheadBeats(bpm: 30), 0.5)
        XCTAssertEqual(HighwaySpeed.slow.lookaheadBeats(bpm: 400), 8)
    }

    func testSpeedIsSavedAndOldSettingsDefaultToNormal() throws {
        var settings = PracticeSettings()
        settings.highwaySpeed = .fast
        let decoded = try JSONDecoder().decode(PracticeSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(decoded.highwaySpeed, .fast)
        let old = try JSONDecoder().decode(PracticeSettings.self, from: Data(#"{"notationStyle":"highway"}"#.utf8))
        XCTAssertEqual(old.highwaySpeed, .normal)
        XCTAssertEqual(old.notationStyle, .highway)
    }
}

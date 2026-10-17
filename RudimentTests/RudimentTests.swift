import XCTest
#if canImport(Rudiment)
@testable import Rudiment
#endif

final class RudimentLibraryTests: XCTestCase {
    func testLibraryContainsAll40PASRudiments() {
        let numbers = RudimentLibrary.all.compactMap(\.number)
        XCTAssertEqual(numbers, Array(1...40))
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

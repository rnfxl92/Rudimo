import XCTest
@testable import Rudimo
@testable import RudimoAudio

/// The tempo and the lead a player asks for reach the sound a bar later: the next bar is generated a
/// moment before it is heard, with what was asked for until then. When that bar plays, the controller
/// must not mistake its tempo or lead for a change the sequencer made by itself.
final class RequestedSettingsTests: XCTestCase {
    /// A running sequencer behind its bridge, driven the way `PracticeEngine` drives it, and what the
    /// practice controller shows: it takes over the sequencer's own changes like `poll()` does.
    private final class Rig {
        static let rate = 48_000.0
        static let frames = 256

        let bridge: RealtimeBridge
        private(set) var bpm: Int
        private(set) var flipped = false
        private var requests: RequestedSettings
        private(set) var last = PlaybackSnapshot()
        /// Host time of the end of the buffer rendered last.
        private(set) var hostSeconds = 0.0
        /// Every bar that was heard, once each, oldest first.
        private(set) var heard: [BarInfo] = []

        /// `bpm` nil: nothing is asked of the sequencer before it starts.
        init(_ rudiment: Rudiment, bpm: Int?, config: SequencerConfig = SequencerConfig(countInBeats: 0)) {
            let core = SequencerCore(sampleRate: Self.rate,
                                     samples: SoundBank.makeSamples(sampleRate: Self.rate, metronome: .click))
            requests = RequestedSettings(bpm: core.bpm, flipped: core.flipped)
            self.bpm = bpm ?? Int(core.bpm)
            bridge = RealtimeBridge(core: core)
            bridge.send(.setPatterns([SequencerPattern(rudiment)], index: 0, generation: 1, refreshRandom: false))
            bridge.send(.setConfig(config))
            if let bpm {
                // As `PracticeController.play()` does: the tempo and the lead are sent before every start.
                bridge.send(.setBPM(Double(bpm), revision: requests.ask(bpm: Double(bpm))))
                bridge.send(.setFlipped(false, revision: requests.ask(flipped: false)))
            }
            bridge.send(.start(seed: 1))
        }

        func ask(lead: Bool) {
            flipped = lead
            bridge.send(.setFlipped(lead, revision: requests.ask(flipped: lead)))
        }

        func ask(bpm: Int) {
            self.bpm = bpm
            bridge.send(.setBPM(Double(bpm), revision: requests.ask(bpm: Double(bpm))))
        }

        /// Renders one buffer (about 5 ms) and lets the controller look at the result.
        @discardableResult
        func step() -> PlaybackSnapshot {
            var left = [Float](repeating: 0, count: Self.frames)
            var right = left
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    bridge.render(frames: Self.frames, left: l.baseAddress!, right: r.baseAddress!, hostSeconds: hostSeconds)
                }
            }
            hostSeconds += Double(Self.frames) / Self.rate
            let snap = bridge.publishedState().snapshot(atHostSeconds: hostSeconds)
            let changes = requests.changes(heardIn: snap)
            if let bpm = changes.bpm { self.bpm = Int(bpm.rounded()) }
            if let flipped = changes.flipped { self.flipped = flipped }
            last = snap
            if let bar = snap.bar, bar.startSample != heard.last?.startSample { heard.append(bar) }
            return snap
        }

        /// Steps until `condition` holds, for at most `seconds` of audio. Returns whether it did.
        @discardableResult
        func run(seconds: Double = 5, until condition: (PlaybackSnapshot) -> Bool) -> Bool {
            for _ in 0..<Int(seconds * Self.rate) / Self.frames where condition(step()) { return true }
            return false
        }

        /// Steps through `seconds` of audio, calling `check` after every step.
        func run(seconds: Double, check: () -> Void = {}) {
            for _ in 0..<Int(seconds * Self.rate) / Self.frames {
                step()
                check()
            }
        }
    }

    /// Two beats: a cycle lasts a second at 120 BPM.
    private var paradiddle: Rudiment { RudimentLibrary.all.first { $0.name == "Single Paradiddle" }! }

    func testALeadSwitchedBackIsNotBroughtBackByTheBarMadeInBetween() {
        let rig = Rig(paradiddle, bpm: 120)
        XCTAssertTrue(rig.run { $0.bar != nil })
        // The player switches to the left lead. A bar with it is generated, but not heard yet,
        rig.ask(lead: true)
        XCTAssertTrue(rig.run { $0.upcomingBars.contains(where: \.flipped) })
        XCTAssertFalse(rig.last.flipped)
        // when they switch back.
        rig.ask(lead: false)
        // That bar plays once. What the controller shows stays the lead asked for last.
        var shownLeft = false
        rig.run(seconds: 2.5) { shownLeft = shownLeft || rig.flipped }
        XCTAssertEqual(rig.heard.map(\.flipped), [false, true, false, false], "the bar made in between is heard once")
        XCTAssertFalse(shownLeft, "a bar made before the second switch brought the first one back")
        XCTAssertFalse(rig.flipped)
    }

    func testATempoSetAgainIsNotBroughtBackByTheBarMadeInBetween() {
        let rig = Rig(paradiddle, bpm: 120)
        XCTAssertTrue(rig.run { $0.bar != nil })
        // 90 is asked for and a bar is generated with it; before it is heard, 100 is asked for.
        rig.ask(bpm: 90)
        XCTAssertTrue(rig.run { $0.upcomingBars.contains { $0.bpm == 90 } })
        rig.ask(bpm: 100)
        var shown: Set<Int> = []
        rig.run(seconds: 3.5) { shown.insert(rig.bpm) }
        XCTAssertEqual(rig.heard.map(\.bpm), [120, 90, 100, 100], "the bar made in between is heard once")
        XCTAssertEqual(shown, [100], "a bar made before the second request brought the first tempo back")
    }

    func testAutoFlipIsStillFollowedAlsoAfterALeadWasAskedFor() {
        let rig = Rig(paradiddle, bpm: 120, config: SequencerConfig(autoFlipEvery: 1, countInBeats: 0))
        // Every cycle flips: from the second bar on the controller shows the lead being heard.
        XCTAssertTrue(rig.run { _ in rig.heard.count == 2 })
        XCTAssertTrue(rig.flipped)
        XCTAssertTrue(rig.run { _ in rig.heard.count == 3 })
        XCTAssertFalse(rig.flipped)
        // A request moves the alternation; once a bar made after it plays, the controller follows again.
        rig.ask(lead: true)
        XCTAssertTrue(rig.run { $0.bar?.leadRevision == 2 })
        var disagreed = false
        rig.run(seconds: 3) { disagreed = disagreed || rig.flipped != rig.last.flipped }
        XCTAssertFalse(disagreed)
        XCTAssertGreaterThanOrEqual(Set(rig.heard.suffix(3).map(\.flipped)).count, 2, "auto-flip went on")
    }

    func testATempoRampIsStillFollowed() {
        let ramp = AccelSettings(enabled: true, mode: .toTarget, startBPM: 120, targetBPM: 126, stepBPM: 2, everyCycles: 1)
        let rig = Rig(paradiddle, bpm: 120, config: SequencerConfig(accel: ramp, countInBeats: 0))
        var disagreed = false
        XCTAssertTrue(rig.run { _ in rig.heard.count == 2 })
        rig.run(seconds: 4) { disagreed = disagreed || Double(rig.bpm) != rig.last.bpm }
        XCTAssertFalse(disagreed)
        XCTAssertEqual(rig.bpm, 126)
    }

    func testWhatTheSequencerDoesIsFollowedEvenIfNothingWasAskedFor() {
        // The sequencer runs on what it was built with: 80 BPM and the right hand's lead.
        let ramp = AccelSettings(enabled: true, mode: .toTarget, startBPM: 120, targetBPM: 126, stepBPM: 2, everyCycles: 1)
        let rig = Rig(paradiddle, bpm: nil, config: SequencerConfig(autoFlipEvery: 1, accel: ramp, countInBeats: 0))
        XCTAssertEqual(rig.bpm, 80)
        XCTAssertTrue(rig.run { _ in rig.heard.count == 1 })
        XCTAssertEqual(rig.bpm, 120, "the ramp's first tempo")
        XCTAssertFalse(rig.flipped)
        XCTAssertTrue(rig.run { _ in rig.heard.count == 2 })
        XCTAssertEqual(rig.bpm, 122)
        XCTAssertTrue(rig.flipped)
    }

    func testBarsCarryTheNewestRequestsTheyWereGeneratedAfter() {
        let rig = Rig(paradiddle, bpm: 120)
        XCTAssertTrue(rig.run { $0.bar != nil })
        rig.ask(lead: true)
        rig.ask(bpm: 100)
        rig.ask(bpm: 110)
        XCTAssertTrue(rig.run { _ in rig.heard.count == 3 })
        // The bar being heard when they were asked for was made before; the ones after it carry them.
        XCTAssertEqual(rig.heard.map(\.leadRevision), [1, 2, 2])
        XCTAssertEqual(rig.heard.map(\.tempoRevision), [1, 3, 3])
        XCTAssertEqual(rig.heard.map(\.flipped), [false, true, true])
        XCTAssertEqual(rig.heard.map(\.bpm), [120, 110, 110])
    }

    func testTimeRunsOnAfterTheLastBarOfALimitedRun() {
        // One cycle of a second, then nothing: what is still on a highway keeps falling.
        let rig = Rig(paradiddle, bpm: 120, config: SequencerConfig(countInBeats: 0, stopAfterCycles: 1))
        XCTAssertTrue(rig.run { $0.bar != nil })
        XCTAssertEqual(rig.last.overrun, 0)
        XCTAssertTrue(rig.run(seconds: 2) { $0.overrun > 0 })
        let first = rig.last
        XCTAssertEqual(first.tick, 48, accuracy: 0.01, "the position stays inside the bar")
        rig.run(seconds: 0.1)
        // A tick lasts 1/48 s at 120 BPM: 0.1 s later the overrun is 4.8 ticks longer.
        XCTAssertEqual(rig.last.overrun - first.overrun, 4.8, accuracy: 0.3)
        XCTAssertEqual(rig.last.bar?.cycle, 0)
        // The highway's playhead is past the end of the cycle (48 ticks) by as much.
        let bar = rig.last.bar!
        XCTAssertEqual(PracticeController.playheadTick(of: rig.last, in: bar), 48 + rig.last.overrun)
        XCTAssertGreaterThan(rig.last.overrun, 4)
        // What the screen holds between two notes does not change with it.
        XCTAssertEqual(rig.last.heldAtNote(of: paradiddle).overrun, 0)
    }

    func testARunWithoutAnEndHasNoOverrun() {
        let rig = Rig(paradiddle, bpm: 120)
        var overran = false
        rig.run(seconds: 3.2) { overran = overran || rig.last.overrun != 0 }
        XCTAssertFalse(overran)
        // Not even when asked about a moment the sequencer has not generated a bar for yet.
        let ahead = rig.bridge.publishedState().snapshot(atHostSeconds: rig.hostSeconds + 3)
        XCTAssertNotNil(ahead.bar)
        XCTAssertEqual(ahead.overrun, 0)
        // A limited run asked the same way is that far past its end.
        let limited = Rig(paradiddle, bpm: 120, config: SequencerConfig(countInBeats: 0, stopAfterCycles: 1))
        limited.run(seconds: 0.5)
        XCTAssertEqual(limited.last.overrun, 0)
        limited.run(seconds: 0.7)   // past the end of its only bar
        let after = limited.bridge.publishedState().snapshot(atHostSeconds: limited.hostSeconds + 3)
        XCTAssertGreaterThan(after.overrun, 96)
    }

    func testABarHeardAMomentAgoIsStillKnown() {
        // One beat at 240 BPM: a bar lasts a quarter of a second. A challenge shown 300 ms behind the
        // sound over earphones that play 200 ms late asks for the bar of half a second ago.
        let short = Rudiment(id: "custom.one-beat", number: nil, name: "One beat", category: .custom, beats: 1,
                             strokes: [Stroke(tick: 0, hand: .right), Stroke(tick: 12, hand: .left)])
        let rig = Rig(short, bpm: 240)
        rig.run(seconds: 2)
        var missing = 0
        rig.run(seconds: 1) {
            if rig.bridge.publishedState().snapshot(atHostSeconds: rig.hostSeconds - 0.55).bar == nil { missing += 1 }
        }
        XCTAssertEqual(missing, 0)
    }

    func testRequestsMergedWhileStoppedKeepTheNewestNumber() {
        let bridge = RealtimeBridge(core: SequencerCore(
            sampleRate: Rig.rate, samples: SoundBank.makeSamples(sampleRate: Rig.rate, metronome: .click)))
        bridge.send(.setFlipped(true, revision: 1))
        bridge.send(.setFlipped(false, revision: 2))
        bridge.send(.setBPM(90, revision: 1))
        bridge.send(.setBPM(100, revision: 2))
        XCTAssertEqual(bridge.pendingCommandCountForTesting, 2)
        bridge.send(.setPatterns([SequencerPattern(paradiddle)], index: 0, generation: 1, refreshRandom: false))
        bridge.send(.setConfig(SequencerConfig(countInBeats: 0)))
        bridge.send(.start(seed: 1))
        var left = [Float](repeating: 0, count: 512)
        var right = left
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                for _ in 0..<40 { bridge.render(frames: 512, left: l.baseAddress!, right: r.baseAddress!, hostSeconds: nil) }
            }
        }
        let bar = bridge.publishedState().snapshot(atHostSeconds: nil).bar
        XCTAssertEqual(bar?.leadRevision, 2)
        XCTAssertEqual(bar?.tempoRevision, 2)
        XCTAssertEqual(bar?.flipped, false)
        XCTAssertEqual(bar?.bpm, 100)
    }
}

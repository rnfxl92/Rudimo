import Foundation
import os

/// Messages from the main thread to the audio thread.
enum EngineCommand {
    case setPatterns([SequencerPattern], index: Int, generation: Int, refreshRandom: Bool)
    case setMix(MixSettings, Groove?)
    case setConfig(SequencerConfig)
    /// `revision` numbers the request; bars generated after it carry the number (`BarInfo.tempoRevision`).
    case setBPM(Double, revision: Int = 0)
    /// `revision` numbers the request; bars generated after it carry the number (`BarInfo.leadRevision`).
    case setFlipped(Bool, revision: Int = 0)
    case setOutputLatency(Int)
    case setSample(index: Int, samples: [Float])
    case setRoutine([RoutineStepPlan])
    case start(seed: UInt64?)
    case stop
    /// Plays a sound `delay` samples after the start of the next buffer, outside the sequence (pad hits,
    /// game effects, stroke previews).
    case trigger(sound: Int, gain: Float, pan: Float, delay: Int)
}

/// Heap values the audio thread replaced. They travel back to the main thread to be released there,
/// so the audio thread never frees memory.
enum EngineGarbage {
    case patterns([SequencerPattern])
    case groove(Groove?)
    case samples([Float])
    case routine([RoutineStepPlan])
}

/// Connects the main thread and the audio render callback without the audio thread ever blocking:
///
/// - The render thread exclusively owns the `SequencerCore`.
/// - Both sides exchange data through a small mailbox guarded by an unfair lock. The main thread
///   takes the lock normally (it may wait briefly); the render thread only *tries* it and, if the
///   lock is busy, simply keeps its current state and tries again on the next buffer.
/// - All render-side buffers are preallocated; mailbox arrays are swapped, never grown, by the
///   render thread. Replaced values are returned as garbage and released on the main thread.
final class RealtimeBridge: @unchecked Sendable {
    private struct Mailbox {
        var commands: [EngineCommand] = []
        var garbage: [EngineGarbage] = []
        var expected: [ExpectedNote] = []
        var published: PublishedState
    }

    /// State touched only by the render thread (after the engine starts).
    private final class RenderContext {
        var core: SequencerCore
        var commands: [EngineCommand] = []
        var garbage: [EngineGarbage] = []

        init(core: SequencerCore) {
            self.core = core
            commands.reserveCapacity(RealtimeBridge.commandCapacity)
            garbage.reserveCapacity(RealtimeBridge.garbageCapacity)
        }
    }

    static let commandCapacity = 128
    static let garbageCapacity = 128
    static let expectedCapacity = 4096

    private let mailbox: OSAllocatedUnfairLock<Mailbox>
    private let context: RenderContext

    init(core: SequencerCore) {
        var box = Mailbox(published: core.publishedState())
        box.commands.reserveCapacity(Self.commandCapacity)
        box.garbage.reserveCapacity(Self.garbageCapacity)
        box.expected.reserveCapacity(Self.expectedCapacity)
        mailbox = OSAllocatedUnfairLock(uncheckedState: box)
        context = RenderContext(core: core)
    }

    // MARK: Render thread

    /// Called from the audio render callback. Never blocks and never allocates.
    func render(frames: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>,
                hostSeconds: Double?) {
        let context = self.context
        _ = mailbox.withLockIfAvailableUnchecked { box in
            swap(&box.commands, &context.commands)
            while !context.garbage.isEmpty && box.garbage.count < box.garbage.capacity {
                box.garbage.append(context.garbage.removeLast())
            }
        }
        for index in context.commands.indices {
            apply(context.commands[index], to: context)
        }
        context.commands.removeAll(keepingCapacity: true)

        context.core.render(frames: frames, left: left, right: right, hostSeconds: hostSeconds)

        _ = mailbox.withLockIfAvailableUnchecked { box in
            box.published = context.core.publishedState()
            context.core.moveExpected(into: &box.expected)
        }
    }

    private func apply(_ command: EngineCommand, to context: RenderContext) {
        switch command {
        case .setPatterns(let patterns, let index, let generation, let refreshRandom):
            var old = patterns
            swap(&context.core.patterns, &old)
            discard(.patterns(old), in: context)
            context.core.patternIndex = min(max(0, index), max(0, patterns.count - 1))
            context.core.generation = generation
            if refreshRandom { context.core.refreshRandomPreview() }
        case .setMix(let mix, let groove):
            context.core.mix = mix
            var old = groove
            swap(&context.core.grooveData, &old)
            discard(.groove(old), in: context)
        case .setConfig(let config):
            context.core.config = config
        case .setBPM(let bpm, let revision):
            context.core.bpm = bpm
            context.core.tempoRevision = revision
        case .setFlipped(let flipped, let revision):
            context.core.flipped = flipped
            context.core.leadRevision = revision
        case .setOutputLatency(let samples):
            context.core.outputLatencySamples = samples
        case .setSample(let index, let samples):
            guard context.core.samples.indices.contains(index) else { return }
            var old = samples
            swap(&context.core.samples[index], &old)
            discard(.samples(old), in: context)
        case .setRoutine(let steps):
            var old = steps
            swap(&context.core.routine, &old)
            discard(.routine(old), in: context)
        case .start(let seed):
            context.core.start(seed: seed)
        case .stop:
            context.core.stop()
        case .trigger(let sound, let gain, let pan, let delay):
            context.core.triggerNow(sound: sound, gain: gain, pan: pan, delay: delay)
        }
    }

    private func discard(_ item: EngineGarbage, in context: RenderContext) {
        // If the garbage list is full the value is released here; that only happens if the main
        // thread stops collecting for a long time.
        if context.garbage.count < context.garbage.capacity {
            context.garbage.append(item)
        }
    }

    // MARK: Main thread

    #if DEBUG
    /// Runs `body` while holding the mailbox lock (tests only).
    func holdLockForTesting(_ body: () -> Void) {
        mailbox.withLockUnchecked { _ in body() }
    }

    /// Commands waiting for the next render (tests only).
    var pendingCommandCountForTesting: Int {
        mailbox.withLockUnchecked { $0.commands.count }
    }

    /// Calls `render` `count` times from inside this (optimized) module, the way the audio
    /// callback does, so allocation tests measure the real render path (tests only).
    func renderRepeatedlyForTesting(count: Int, frames: Int, left: UnsafeMutablePointer<Float>,
                                    right: UnsafeMutablePointer<Float>, sampleRate: Double) {
        var i = 0
        while i < count {
            render(frames: frames, left: left, right: right, hostSeconds: Double(i * frames) / sampleRate)
            i += 1
        }
    }
    #endif

    func send(_ command: EngineCommand) {
        var garbage: [EngineGarbage] = []
        var replaced: EngineCommand?
        mailbox.withLockUnchecked { box in
            // While the engine is paused nothing drains the mailbox; replace a queued command of the
            // same kind so slider drags and repeated selections don't pile up for the next render.
            if let slot = Self.coalescibleIndex(of: command, in: box.commands) {
                var merged = command
                // A random-preview refresh requested by the replaced command must still happen.
                if case .setPatterns(let patterns, let index, let generation, let refresh) = command,
                   case .setPatterns(_, _, _, let earlierRefresh) = box.commands[slot] {
                    merged = .setPatterns(patterns, index: index, generation: generation,
                                          refreshRandom: refresh || earlierRefresh)
                }
                replaced = box.commands[slot]   // Released after the lock, like garbage.
                box.commands[slot] = merged
            } else {
                box.commands.append(command)
            }
            swap(&garbage, &box.garbage)
        }
        restoreCapacity()
        _ = (garbage, replaced)  // Released here, on the calling (main) thread.
    }

    /// Index of a queued command that `command` can overwrite: the same setting, with no start or
    /// stop after it (those must see the values queued before them). Patterns never move across a
    /// config change either, because a random-preview refresh reads `randomEvery` from the config.
    private static func coalescibleIndex(of command: EngineCommand, in commands: [EngineCommand]) -> Int? {
        for index in commands.indices.reversed() {
            switch (commands[index], command) {
            case (.start, _), (.stop, _), (.setConfig, .setPatterns), (.setPatterns, .setConfig):
                return nil
            case (.setPatterns, .setPatterns), (.setMix, .setMix), (.setConfig, .setConfig), (.setBPM, .setBPM),
                 (.setFlipped, .setFlipped), (.setOutputLatency, .setOutputLatency), (.setRoutine, .setRoutine):
                return index
            case (.setSample(let queued, _), .setSample(let new, _)) where queued == new:
                return index
            default:
                continue
            }
        }
        return nil
    }

    func publishedState() -> PublishedState {
        mailbox.withLockUnchecked { $0.published }
    }

    /// Takes the expected notes published so far (and releases returned garbage).
    func drainExpected() -> [ExpectedNote] {
        var notes: [ExpectedNote] = []
        var garbage: [EngineGarbage] = []
        mailbox.withLockUnchecked { box in
            swap(&notes, &box.expected)
            swap(&garbage, &box.garbage)
        }
        restoreCapacity()
        return notes
    }

    /// Gives the mailbox fresh, preallocated arrays after the main thread took the old ones.
    /// Allocation happens here on the main thread, outside the lock.
    private func restoreCapacity() {
        let (needsExpected, needsGarbage) = mailbox.withLockUnchecked { box in
            (box.expected.capacity < Self.expectedCapacity, box.garbage.capacity < Self.garbageCapacity)
        }
        guard needsExpected || needsGarbage else { return }
        var expected: [ExpectedNote] = []
        var garbage: [EngineGarbage] = []
        if needsExpected { expected.reserveCapacity(Self.expectedCapacity) }
        if needsGarbage { garbage.reserveCapacity(Self.garbageCapacity) }
        mailbox.withLockUnchecked { box in
            if needsExpected && box.expected.capacity < Self.expectedCapacity {
                expected.append(contentsOf: box.expected)
                swap(&expected, &box.expected)
            }
            if needsGarbage && box.garbage.capacity < Self.garbageCapacity {
                garbage.append(contentsOf: box.garbage)
                swap(&garbage, &box.garbage)
            }
        }
    }
}

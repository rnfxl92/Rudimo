import SwiftUI
import QuartzCore
import RudimoAudio

/// The rudiment highway: notes fall in an L and an R lane toward the judgment line, drawn like the song
/// stage's highway (`HighwayPaint`). Practice shows it as a notation style; a challenge adds hits, misses
/// and pressed receivers. Drawn with Canvas every display frame from the engine's live playhead, so
/// motion is smooth. It fills the size it is given.
struct HighwayView: View {
    @Environment(PracticeController.self) private var controller
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let rudiment: Rudiment
    var large = false
    /// Challenge stage: draws hits, misses and pressed receivers from the running game.
    var stage = false

    /// What the stage draws on top of the notes, captured once per frame.
    struct Effects {
        var now: Double = 0
        var judged: [NoteKey: Grade] = [:]
        var recent: [JudgmentEvent] = []
        var lastTap: [Hand: Double] = [:]
        var fever = false
    }

    /// How long a receiver stays lit after its pad is hit, or after a note reaches it in practice.
    private static let pressSeconds = 0.12
    /// Life of the shape a hit leaves, as on the song stage; the grade's name stays a little longer.
    private static let hitSeconds = 0.28

    var body: some View {
        let flipped = controller.flipped
        // VoiceOver reads the hands as they are drawn, not as the pattern is stored.
        let spokenSticking = rudiment.stickingText(flipped: controller.soundingFlipped)
        let fever = stage && controller.hud.isFever
        let speed = controller.settings.highwaySpeed
        let selectedBPM = Double(controller.bpm)
        TimelineView(.animation(minimumInterval: nil, paused: !controller.isPlaying)) { _ in
            // Read the playhead here, not inside the renderer: Canvas redraws only when its captured
            // inputs change, so a playhead read inside it froze the highway on its first frame.
            // Enough cycles for the longest lookahead even when later cycles are 1-beat patterns
            // (a routine may switch to a shorter one), plus the one being played.
            let playhead = controller.livePlayhead(lookaheadCycles: Int(HighwaySpeed.maxLookaheadBeats) + 2)
            // The tempo being heard sets the speed, so a ramp or a just-changed tempo doesn't jump.
            let bpm = playhead?.bpm ?? selectedBPM
            let lookahead = speed.lookaheadBeats(bpm: bpm)
            let effects = stage
                ? Effects(now: CACurrentMediaTime(), judged: controller.judgedNotes, recent: controller.recentJudgments,
                          lastTap: controller.lastPadTap, fever: fever)
                : Effects()
            // Only a challenge has notes below the line; in practice they are gone as they reach it.
            let lateBeats = stage ? controller.lateHitSeconds * bpm / 60 : 0
            Canvas { context, size in
                draw(in: context, size: size, playhead: playhead, flipped: flipped, lookaheadBeats: lookahead,
                     bpm: bpm, lateBeats: lateBeats, effects: effects)
            }
        }
        .background(HighwayPaint.panel)
        .overlay {
            if fever {
                Rectangle().strokeBorder(HandPalette.apricot, lineWidth: 3)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: fever)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "노트 하이웨이: \(spokenSticking)"))
        .accessibilityIdentifier("note-highway")
    }

    /// One note as a frame draws it.
    struct FallingNote: Equatable {
        /// The stroke as drawn, with its cycle's lead applied.
        var stroke: Stroke
        /// Ticks from the start of the current cycle; negative for a note of the cycle before.
        var tick: Double
        /// Ticks to the nearest stroke the same hand plays (see `Rudiment.sameHandGaps`).
        var sameHandGap: Int
        /// Went by without being played (challenge): drawn grey.
        var missed = false
    }

    /// What one frame shows, worked out apart from the drawing so it can be tested.
    struct Frame: Equatable {
        /// In the order they are played.
        var notes: [FallingNote] = []
        /// Practice: the hands whose note has just reached the line. Their receivers are lit.
        var sounding: Set<Hand> = []
    }

    /// The notes on the highway `now` ticks into `cycles[0]`, up to the tick `horizon`.
    /// - Parameters:
    ///   - passed: The cycle played before `cycles[0]`, if known.
    ///   - passedStretch: How many times longer a tick of that cycle lasted than one does now.
    ///   - isPlaying: False for the stopped preview, which keeps every note.
    ///   - stage: A challenge: notes leave when they are struck, not when they reach the line.
    ///   - pressTicks: How long a receiver stays lit after a note reaches it in practice.
    nonisolated static func frame(passed: PracticeController.CyclePreview?, passedStretch: Double = 1,
                                  cycles: [PracticeController.CyclePreview],
                                  now: Double, horizon: Double, isPlaying: Bool, stage: Bool,
                                  judged: [NoteKey: Grade], pressTicks: Double) -> Frame {
        var frame = Frame()
        /// What a cycle's gaps depend on: itself and the cycles on either side.
        struct GapKey: Hashable {
            var id: String, flipped: Bool
            var before: String, beforeFlipped: Bool
            var after: String, afterFlipped: Bool
            /// The cycle before can still be a custom pattern as it was before an edit, under the same
            /// id: it (-1) and the cycle after it (0) keep entries of their own.
            var slot: Int
        }
        // Most cycles in a frame are the same pattern between the same neighbors.
        var gapsByKey: [GapKey: [Int]] = [:]
        // The cycle before is number -1: it ends where the current one starts.
        func played(_ position: Int) -> PracticeController.CyclePreview? {
            position == -1 ? passed : (cycles.indices.contains(position) ? cycles[position] : nil)
        }
        var cycleStart = passed.map { -Double($0.rudiment.totalTicks) } ?? 0
        for position in (passed == nil ? 0 : -1)..<cycles.count {
            guard let preview = played(position) else { continue }
            // This cycle and the ones after it are still above the top edge.
            if cycleStart > horizon { break }
            // A neighbor that isn't known (before the first cycle drawn, after the last one predicted)
            // is taken to be this pattern again: usually it is, and then the heads keep their shape
            // when it turns up.
            let before = played(position - 1) ?? preview, after = played(position + 1) ?? preview
            let key = GapKey(id: preview.rudiment.id, flipped: preview.flipped,
                             before: before.rudiment.id, beforeFlipped: before.flipped,
                             after: after.rudiment.id, afterFlipped: after.flipped,
                             slot: passed != nil && position <= 0 ? position : 1)
            let gaps = gapsByKey[key] ?? preview.rudiment.sameHandGaps(
                flipped: preview.flipped, before: (before.rudiment, before.flipped), after: (after.rudiment, after.flipped))
            gapsByKey[key] = gaps
            // The cycle before may have been played at another tempo: its notes are placed by the
            // time since they were due, in ticks of the current tempo.
            let scale = position == -1 ? passedStretch : 1
            for (index, stroke) in preview.rudiment.strokes.enumerated() {
                let tick = (cycleStart + Double(stroke.tick)) * scale
                let shown = stroke.flipped(preview.flipped)
                let grade = isPlaying ? judged[NoteKey(cycle: preview.cycle, strokeIndex: index)] : nil
                if stage {
                    // A note that was struck leaves the highway where it was hit, with the right hand or
                    // the wrong one (its effect is drawn apart): the scorer has used it up either way.
                    // Only a note nobody played stays, greyed out.
                    if let grade, grade != .miss { continue }
                } else if isPlaying, tick <= now {
                    // In practice a note is played as it reaches the line: its receiver lights up with
                    // the sound, and the note is gone.
                    if now - tick < pressTicks { frame.sounding.insert(shown.hand) }
                    continue
                }
                frame.notes.append(FallingNote(stroke: shown, tick: tick, sameHandGap: gaps[index], missed: grade != nil))
            }
            cycleStart += Double(preview.rudiment.totalTicks)
        }
        return frame
    }

    private func draw(in context: GraphicsContext, size: CGSize, playhead: PracticeController.LivePlayhead?,
                      flipped: Bool, lookaheadBeats: Double, bpm: Double, lateBeats: Double, effects: Effects) {
        guard size.width > 0, size.height > 0 else { return }
        // With a beat duration of 1 the field counts in beats; ticks are converted on the way in.
        let field = HighwayField(size: size, beatDuration: 1, visibleBeats: lookaheadBeats)
        let ticksPerBeat = Double(Timing.ticksPerBeat)
        let secondsPerTick = 60 / max(bpm, 1) / ticksPerBeat

        // While playing, draw the cycles the engine will actually play; otherwise preview this rudiment
        // with its first note a little above the line (at slow tempos less than a beat is on screen, and
        // a fixed half beat put that note at the very top).
        let cycles: [PracticeController.CyclePreview] = playhead?.cycles
            ?? Array(repeating: .init(rudiment: rudiment, flipped: flipped, isGap: false), count: Int(lookaheadBeats) + 2)
        let now = playhead?.tick ?? -ticksPerBeat * min(0.5, lookaheadBeats * 0.3)
        func y(_ tick: Double) -> CGFloat { field.y((tick - now) / ticksPerBeat) }

        HighwayPaint.lanes(in: context, field: field)
        if effects.fever && !reduceMotion { drawFeverStreaks(in: context, field: field, now: effects.now) }

        // A cycle that starts beyond this tick is still above the top edge.
        let horizon = now + Double((field.targetY + field.side) / field.speed) * ticksPerBeat
        let frame = Self.frame(passed: playhead?.passed?.cycle,
                               passedStretch: playhead?.passed?.stretch(at: bpm) ?? 1,
                               cycles: cycles, now: now, horizon: horizon,
                               isPlaying: playhead != nil, stage: stage, judged: effects.judged,
                               pressTicks: Self.pressSeconds / secondsPerTick)

        var cycleStart = 0.0
        var currentBeat: (number: Int, isDownbeat: Bool)?
        for preview in cycles {
            let length = Double(preview.rudiment.totalTicks)
            // This cycle and the ones after it are still above the top edge.
            if y(cycleStart) < -field.side { break }
            if playhead != nil, now >= cycleStart, now < cycleStart + length {
                let beat = Int((now - cycleStart) / ticksPerBeat)
                currentBeat = (beat + 1, beat == 0)
            }
            // Gap cycles are tinted: no click there, keep time yourself. White, because a warm wash
            // would read as the right hand's color.
            if preview.isGap {
                let top = max(0, y(cycleStart + length)), bottom = min(field.targetY, y(cycleStart))
                if bottom > top {
                    context.fill(Path(CGRect(x: 0, y: top, width: size.width, height: bottom - top)),
                                 with: .color(.white.opacity(0.07)))
                }
            }
            for beat in 0..<preview.rudiment.beats {
                let tick = cycleStart + Double(beat) * ticksPerBeat
                guard tick > now else { continue }
                let lineY = y(tick)
                if lineY < -HighwayPaint.beatFontSize(field) { break }
                HighwayPaint.beatLine(in: context, field: field, y: lineY, number: beat + 1, isDownbeat: beat == 0)
            }
            cycleStart += length
        }

        HighwayPaint.judgmentLine(in: context, field: field, current: currentBeat)
        HighwayPaint.receivers(in: context, field: field) { hand in
            if stage, let tap = effects.lastTap[hand] {
                let age = effects.now - tap
                return age >= 0 && age < Self.pressSeconds
            }
            return frame.sounding.contains(hand)
        }
        // Later notes first, so a closer note is drawn over one it overlaps.
        for note in frame.notes.reversed() {
            let gap = CGFloat(note.sameHandGap) / CGFloat(ticksPerBeat) * field.speed
            let height = field.noteHeight(sameHandGap: gap)
            let noteY = field.noteY((note.tick - now) / ticksPerBeat, height: height, lateWindow: lateBeats)
            guard noteY > -field.side, noteY - field.side / 2 < size.height else { continue }
            let stroke = note.stroke
            HighwayPaint.note(in: context, field: field, hand: stroke.hand, y: noteY,
                              height: height,
                              accent: stroke.accent,
                              graces: stroke.ornament == .flam ? 1 : stroke.ornament == .drag ? 2 : 0,
                              buzz: stroke.ornament == .buzz,
                              color: note.missed ? Color.gray.opacity(0.45) : nil)
        }

        // Each lane names only its latest judgment so fast notes don't pile up text.
        let latest = Dictionary(effects.recent.map { ($0.judgment.note.hand, $0) }, uniquingKeysWith: { _, new in new })
        for event in effects.recent {
            drawJudgment(event, in: context, field: field, now: effects.now, beatsPerSecond: bpm / 60,
                         lateBeats: lateBeats, showsTitle: latest[event.judgment.note.hand] == event)
        }

        if playhead?.isGap == true {
            context.draw(Text(String(localized: "🔇 혼자 템포 유지")).font(.headline).foregroundStyle(.white.opacity(0.8)),
                         at: CGPoint(x: size.width / 2, y: 24))
        }
    }

    /// The shape a strike leaves where the note was when it was hit (early above the line, late below
    /// it), the grade's name over the receiver, and FAST / SLOW under it for hits off the center.
    private func drawJudgment(_ event: JudgmentEvent, in context: GraphicsContext, field: HighwayField, now: Double,
                              beatsPerSecond: Double, lateBeats: Double, showsTitle: Bool) {
        let age = now - event.hostTime
        guard age >= 0, age < GameSession.effectSeconds else { return }
        let judgment = event.judgment
        let grade = judgment.grade
        let hand = judgment.note.hand
        // A note that went by untouched has no strike to draw; it greys out and falls away.
        if let offset = judgment.offsetMs {
            HighwayPaint.hit(in: context, field: field, hand: hand,
                             y: field.impactY(-offset / 1000 * beatsPerSecond, lateWindow: lateBeats),
                             progress: age / Self.hitSeconds, grade: grade, reduceMotion: reduceMotion)
        }
        guard showsTitle else { return }
        let progress = age / GameSession.effectSeconds
        let fade = 1 - progress * progress
        // Hits rise from the receiver; misses stay small just above it, out of the way of the coming notes.
        let drift = reduceMotion ? 0 : CGFloat(progress) * 18
        let x = field.column(hand)
        let titleY = field.targetY - field.receiverSide / 2 - (grade.keepsCombo ? 22 + drift : 14)
        // Labels sit on a dark plate so they stay readable over notes of the same color.
        func label(_ text: Text, at point: CGPoint) {
            let resolved = context.resolve(text)
            let size = resolved.measure(in: CGSize(width: field.size.width / 2, height: 100))
            let plate = CGRect(x: point.x - size.width / 2 - 6, y: point.y - size.height / 2 - 2,
                               width: size.width + 12, height: size.height + 4)
            context.fill(Path(plate), with: .color(HighwayPaint.panel.opacity(0.85 * fade)))
            context.draw(resolved, at: point)
        }
        label(Text(grade.title)
                .font(.system(size: grade.keepsCombo ? (large ? 24 : 19) : (large ? 17 : 14), weight: .black,
                              design: .monospaced))
                .foregroundStyle(grade.color.opacity(fade)),
              at: CGPoint(x: x, y: titleY))
        if grade == .good || grade == .ok, let offset = judgment.offsetMs {
            let early = offset < 0
            label(Text(verbatim: early ? "FAST" : "SLOW")
                    .font(.system(size: large ? 13 : 11, weight: .heavy, design: .monospaced))
                    // Not cyan and orange: beside mint and apricot lanes those look like hand colors.
                    .foregroundStyle(Color.white.opacity(fade)),
                  at: CGPoint(x: x, y: titleY + (large ? 21 : 18)))
        }
    }

    /// Fever: dots of light rise through the lanes.
    private func drawFeverStreaks(in context: GraphicsContext, field: HighwayField, now: Double) {
        let laneWidth = (field.size.width - field.gutter) / 2
        for (index, hand) in [Hand.left, .right].enumerated() {
            let minX = hand == .left ? 0 : field.size.width - laneWidth
            for k in 0..<6 {
                let seed = Double(index * 6 + k)
                let x = minX + laneWidth * (0.1 + 0.8 * Self.noise(seed))
                let length = field.targetY * (0.10 + 0.10 * Self.noise(seed + 0.5))
                let speed = field.targetY * (0.5 + 0.5 * Self.noise(seed + 0.25))
                let travel = field.targetY + length
                let top = field.targetY - (now * speed + Self.noise(seed + 0.75) * travel)
                    .truncatingRemainder(dividingBy: travel)
                let streak = CGRect(x: (x - 2).rounded(), y: top, width: 4, height: length)
                context.fill(Path(streak), with: .linearGradient(
                    Gradient(colors: [HandPalette.apricot.opacity(0), Color.yellow.opacity(0.4)]),
                    startPoint: CGPoint(x: x, y: streak.minY), endPoint: CGPoint(x: x, y: streak.maxY)))
            }
        }
    }

    /// Deterministic pseudo-random value in 0..<1 for effect layouts.
    private static func noise(_ x: Double) -> Double {
        let v = sin(x * 12.9898 + 78.233) * 43_758.5453
        return v - v.rounded(.down)
    }
}

/// The practice highway: the sticking on top and the falling notes under it, as one dark block.
struct RudimentHighway: View {
    @Environment(PracticeController.self) private var controller
    let rudiment: Rudiment
    /// Playhead position in ticks, or nil when this rudiment is not playing.
    var playheadTick: Double?
    var large = false

    var body: some View {
        let current = playheadTick.flatMap { tick in rudiment.strokes.lastIndex { Double($0.tick) <= tick } }
        VStack(spacing: 0) {
            StickingStrip(strokes: rudiment.strokes.map { $0.flipped(controller.soundingFlipped) }, current: current ?? 0,
                          lit: current != nil)
                .padding(8)
            HighwayView(rudiment: rudiment, large: large)
                .overlay { CountdownOverlay(large: large) }
        }
        .background(HighwayPaint.panel)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .environment(\.colorScheme, .dark)
    }
}

extension Grade {
    /// Color of the grade in the HUD and the stage effects.
    var color: Color {
        switch self {
        case .perfect: .green
        case .good: .teal
        case .ok: .yellow
        case .wrongHand: .purple
        case .miss: .red
        }
    }
}

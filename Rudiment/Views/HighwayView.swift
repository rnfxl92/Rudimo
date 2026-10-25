import SwiftUI
import QuartzCore
import RudimentAudio

/// Rhythm-game style view: notes fall in an L and an R lane towards a hit line.
/// Drawn with Canvas every display frame from the engine's live playhead, so motion is smooth.
///
/// Readability follows rhythm-game conventions: a dark playfield so the lane colors stand out,
/// a beat grid with clear weights (cycle start, beat, half beat) and beat numbers, note-shaped
/// targets on the hit line, and a scroll speed set in seconds so notes fall equally fast at any tempo.
struct HighwayView: View {
    @Environment(PracticeController.self) private var controller
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let rudiment: Rudiment
    var large = false
    /// Challenge stage: fills the height it is given and draws hits, misses and lane flashes.
    var stage = false

    /// What the stage draws on top of the notes, captured once per frame.
    struct Effects {
        var now: Double = 0
        var judged: [NoteKey: Grade] = [:]
        var recent: [JudgmentEvent] = []
        var lastTap: [Hand: Double] = [:]
        var fever = false
    }

    /// The playfield stays dark in light mode too: it is a screen to read, like a game's.
    static let fieldColor = Color(red: 0.07, green: 0.08, blue: 0.12)

    var body: some View {
        let flipped = controller.flipped
        let fever = stage && controller.hud.isFever
        let speed = controller.settings.highwaySpeed
        let selectedBPM = Double(controller.bpm)
        TimelineView(.animation(minimumInterval: nil, paused: !controller.isPlaying)) { _ in
            // Read the playhead here, not inside the renderer: Canvas redraws only when its captured
            // inputs change, so a playhead read inside it froze the highway on its first frame.
            // Enough cycles for the longest lookahead even when later cycles are 1-beat patterns
            // (a routine may switch to a shorter one), plus the one just passed.
            let playhead = controller.livePlayhead(lookaheadCycles: Int(HighwaySpeed.maxLookaheadBeats) + 2)
            // The tempo being heard sets the speed, so a ramp or a just-changed tempo doesn't jump.
            let lookahead = speed.lookaheadBeats(bpm: playhead?.bpm ?? selectedBPM)
            let effects = stage
                ? Effects(now: CACurrentMediaTime(), judged: controller.judgedNotes, recent: controller.recentJudgments,
                          lastTap: controller.lastPadTap, fever: fever)
                : Effects()
            Canvas { context, size in
                draw(in: context, size: size, playhead: playhead, flipped: flipped, lookaheadBeats: lookahead,
                     effects: effects)
            }
        }
        .frame(height: stage ? nil : (large ? 380 : 260))
        .frame(maxHeight: stage ? .infinity : nil)
        .background(Self.fieldColor)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay {
            if fever {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Color.orange.gradient, lineWidth: 3)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: fever)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "노트 하이웨이: \(rudiment.stickingText)"))
    }

    // MARK: Layout

    private struct Geometry {
        var size: CGSize
        var laneWidth: CGFloat
        var hitY: CGFloat
        var noteWidth: CGFloat
        var noteHeight: CGFloat
        var accentHeight: CGFloat

        func laneX(_ hand: Hand) -> CGFloat {
            (hand == .left ? 0 : laneWidth) + laneWidth / 2
        }
    }

    private func draw(in context: GraphicsContext, size: CGSize, playhead: PracticeController.LivePlayhead?,
                      flipped: Bool, lookaheadBeats: Double, effects: Effects) {
        let laneWidth = size.width / 2
        let scale: CGFloat = large ? 1.3 : 1
        let geometry = Geometry(size: size, laneWidth: laneWidth, hitY: size.height * (stage ? 0.85 : 0.8),
                                noteWidth: min(laneWidth * 0.72, 220), noteHeight: 16 * scale, accentHeight: 24 * scale)
        let hitY = geometry.hitY
        let lookahead = lookaheadBeats * Double(Timing.ticksPerBeat)
        let pixelsPerTick = hitY / lookahead

        // While playing, draw the cycles the engine will actually play; otherwise preview this rudiment.
        let cycles: [PracticeController.CyclePreview] = playhead?.cycles
            ?? Array(repeating: .init(rudiment: rudiment, flipped: flipped, isGap: false), count: 4)
        let now = playhead?.tick ?? -Double(Timing.ticksPerBeat)
        func y(_ tick: Double) -> CGFloat { hitY - CGFloat((tick - now) * pixelsPerTick) }

        drawLanes(in: context, geometry: geometry, effects: effects)

        // Grid and notes, cycle by cycle.
        var cycleStart = 0.0
        var visibleNotes: [(stroke: Stroke, center: CGPoint, passed: Bool, missed: Bool)] = []
        for preview in cycles {
            let length = Double(preview.rudiment.totalTicks)
            if cycleStart > now + lookahead * 1.1 { break }
            if cycleStart + length >= now - lookahead * 0.3 {
                // Gap cycles are tinted: no click there, keep time yourself.
                if preview.isGap {
                    let top = y(cycleStart + length), bottom = y(cycleStart)
                    context.fill(Path(CGRect(x: 0, y: top, width: size.width, height: bottom - top)),
                                 with: .color(.orange.opacity(0.10)))
                }
                drawGrid(in: context, geometry: geometry, beats: preview.rudiment.beats, cycleStart: cycleStart, y: y)
                for (index, stroke) in preview.rudiment.strokes.enumerated() {
                    let tick = cycleStart + Double(stroke.tick)
                    let noteY = y(tick)
                    guard noteY > -40, noteY < size.height + 40 else { continue }
                    let grade = playhead == nil ? nil : effects.judged[NoteKey(cycle: preview.cycle, strokeIndex: index)]
                    // A hit note bursts at the hit line (drawn below) and leaves the highway.
                    if let grade, grade.keepsCombo { continue }
                    let shown = stroke.flipped(preview.flipped)
                    visibleNotes.append((shown, CGPoint(x: geometry.laneX(shown.hand), y: noteY),
                                         tick < now - 1, grade != nil))
                }
            }
            cycleStart += length
        }

        let pulses = stage && playhead != nil && !reduceMotion
        drawTargets(in: context, geometry: geometry, effects: effects, beatPulse: pulses ? beatPulse(at: now) : 0)
        // Later notes first, so a closer note is drawn over one it overlaps.
        for note in visibleNotes.reversed() {
            drawNote(note.stroke, in: context, geometry: geometry, center: note.center, passed: note.passed,
                     missed: note.missed)
        }

        // Notes fade in at the top instead of popping out of the edge.
        let fadeHeight = size.height * 0.14
        context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: fadeHeight)),
                     with: .linearGradient(Gradient(colors: [Self.fieldColor, Self.fieldColor.opacity(0)]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: fadeHeight)))

        // Each lane names only its latest judgment so fast notes don't pile up text.
        let latest = Dictionary(effects.recent.map { ($0.judgment.note.hand, $0) }, uniquingKeysWith: { _, new in new })
        for event in effects.recent {
            drawJudgment(event, in: context, geometry: geometry, now: effects.now,
                         showsTitle: latest[event.judgment.note.hand] == event)
        }

        if playhead?.isGap == true {
            context.draw(Text(String(localized: "🔇 혼자 템포 유지")).font(.headline).foregroundStyle(.white.opacity(0.8)),
                         at: CGPoint(x: size.width / 2, y: 24))
        }
    }

    private func drawLanes(in context: GraphicsContext, geometry: Geometry, effects: Effects) {
        let size = geometry.size
        for (index, hand) in [Hand.left, Hand.right].enumerated() {
            let lane = CGRect(x: CGFloat(index) * geometry.laneWidth, y: 0, width: geometry.laneWidth, height: size.height)
            // A soft column of the hand's color, brightest at the hit line where the eye ends up.
            context.fill(Path(lane), with: .linearGradient(
                Gradient(colors: [hand.color.opacity(0.04), hand.color.opacity(effects.fever ? 0.30 : 0.18)]),
                startPoint: CGPoint(x: lane.midX, y: 0), endPoint: CGPoint(x: lane.midX, y: geometry.hitY)))
            // The lane lights up briefly where a pad was just hit.
            if let tap = effects.lastTap[hand] {
                let age = effects.now - tap
                if age >= 0, age < 0.18 {
                    let glow = CGRect(x: lane.minX, y: geometry.hitY - size.height * 0.3, width: geometry.laneWidth,
                                      height: size.height - geometry.hitY + size.height * 0.3)
                    context.fill(Path(glow), with: .linearGradient(
                        Gradient(colors: [hand.color.opacity(0), hand.color.opacity(0.45 * (1 - age / 0.18))]),
                        startPoint: CGPoint(x: glow.midX, y: glow.minY), endPoint: CGPoint(x: glow.midX, y: glow.maxY)))
                }
            }
            // Fever: streaks of light rise through the lanes.
            if effects.fever && !reduceMotion {
                for k in 0..<6 {
                    let seed = Double(index * 6 + k)
                    let x = lane.minX + geometry.laneWidth * (0.1 + 0.8 * Self.noise(seed))
                    let length = geometry.hitY * (0.12 + 0.12 * Self.noise(seed + 0.5))
                    let speed = geometry.hitY * (0.5 + 0.5 * Self.noise(seed + 0.25))
                    let travel = geometry.hitY + length
                    let top = geometry.hitY - (effects.now * speed + Self.noise(seed + 0.75) * travel)
                        .truncatingRemainder(dividingBy: travel)
                    let streak = CGRect(x: x - 1.5, y: top, width: 3, height: length)
                    context.fill(Path(roundedRect: streak, cornerRadius: 1.5), with: .linearGradient(
                        Gradient(colors: [Color.orange.opacity(0), Color.yellow.opacity(0.45)]),
                        startPoint: CGPoint(x: x, y: streak.minY), endPoint: CGPoint(x: x, y: streak.maxY)))
                }
            }
            // Outside the stage nothing below names the lanes.
            if !stage {
                context.draw(Text(hand.rawValue).font(.system(size: large ? 26 : 20, weight: .heavy, design: .rounded))
                                .foregroundStyle(hand.color.opacity(0.7)),
                             at: CGPoint(x: lane.midX, y: geometry.hitY + (size.height - geometry.hitY) / 2))
            }
        }
        context.stroke(Path { $0.move(to: CGPoint(x: geometry.laneWidth, y: 0))
                              $0.addLine(to: CGPoint(x: geometry.laneWidth, y: size.height)) },
                       with: .color(.white.opacity(0.12)), lineWidth: 1)
    }

    /// Cycle start, beats and half beats with distinct weights (lighter "and" lines help counting),
    /// and the beat number at the left edge.
    private func drawGrid(in context: GraphicsContext, geometry: Geometry, beats: Int, cycleStart: Double,
                          y: (Double) -> CGFloat) {
        let width = geometry.size.width
        func line(at lineY: CGFloat, color: Color, width lineWidth: CGFloat, dash: [CGFloat] = []) {
            guard lineY > -2, lineY < geometry.size.height + 2 else { return }
            context.stroke(Path { $0.move(to: CGPoint(x: 0, y: lineY)); $0.addLine(to: CGPoint(x: width, y: lineY)) },
                           with: .color(color), style: StrokeStyle(lineWidth: lineWidth, dash: dash))
        }
        for beat in 0..<beats {
            let beatTick = cycleStart + Double(beat * Timing.ticksPerBeat)
            let beatY = y(beatTick)
            line(at: beatY, color: .white.opacity(beat == 0 ? 0.5 : 0.24), width: beat == 0 ? 2.5 : 1.2)
            line(at: y(beatTick + Double(Timing.ticksPerBeat) / 2), color: .white.opacity(0.08), width: 1, dash: [4, 6])
            if beatY > 12, beatY < geometry.hitY - 6 {
                context.draw(Text(verbatim: "\(beat + 1)")
                                .font(.system(size: large ? 15 : 12, weight: beat == 0 ? .heavy : .semibold,
                                              design: .rounded).monospacedDigit())
                                .foregroundStyle(.white.opacity(beat == 0 ? 0.9 : 0.65)),
                             at: CGPoint(x: 10, y: beatY - 9), anchor: .leading)
            }
        }
    }

    /// 1 on each beat, fading to 0 before the next, so the hit line throbs with the pulse.
    private func beatPulse(at tick: Double) -> Double {
        let beat = Double(Timing.ticksPerBeat)
        let phase = (tick.truncatingRemainder(dividingBy: beat) + beat).truncatingRemainder(dividingBy: beat) / beat
        return exp(-phase * 6)
    }

    /// The hit line with a note-shaped target in each lane, lit when its pad is hit. Its glow swells on
    /// every beat during a challenge.
    private func drawTargets(in context: GraphicsContext, geometry: Geometry, effects: Effects, beatPulse: Double) {
        let hitY = geometry.hitY
        let width = geometry.size.width
        let lineColor: Color = effects.fever ? .orange : .white
        context.stroke(Path { $0.move(to: CGPoint(x: 0, y: hitY)); $0.addLine(to: CGPoint(x: width, y: hitY)) },
                       with: .color(lineColor.opacity(0.25 + 0.3 * beatPulse)), lineWidth: 8 + 6 * beatPulse)
        context.stroke(Path { $0.move(to: CGPoint(x: 0, y: hitY)); $0.addLine(to: CGPoint(x: width, y: hitY)) },
                       with: .color(lineColor.opacity(0.9)), lineWidth: 2)
        for hand in [Hand.left, .right] {
            let height = geometry.noteHeight + 8
            let rect = CGRect(x: geometry.laneX(hand) - geometry.noteWidth / 2 - 4, y: hitY - height / 2,
                              width: geometry.noteWidth + 8, height: height)
            let shape = Path(roundedRect: rect, cornerRadius: 6)
            var lit = 0.0
            if let tap = effects.lastTap[hand] {
                let age = effects.now - tap
                if age >= 0, age < 0.15 { lit = 1 - age / 0.15 }
            }
            context.fill(shape, with: .color(hand.color.opacity(0.15 + 0.55 * lit)))
            context.stroke(shape, with: .color(hand.color.opacity(0.9)), lineWidth: 2)
        }
    }

    private func drawNote(_ stroke: Stroke, in context: GraphicsContext, geometry: Geometry, center: CGPoint,
                          passed: Bool, missed: Bool) {
        let height = stroke.accent ? geometry.accentHeight : geometry.noteHeight
        let width = geometry.noteWidth
        let rect = CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
        let shape = Path(roundedRect: rect, cornerRadius: 5)
        let base = missed ? Color.gray : stroke.hand.color
        let opacity = missed ? 0.4 : (passed ? 0.3 : 1)
        // A lighter top edge gives the note body; the darker outline keeps neighbors apart.
        context.fill(shape, with: .color(base.opacity(opacity)))
        context.fill(shape, with: .linearGradient(
            Gradient(colors: [.white.opacity(0.4 * opacity), .white.opacity(0)]),
            startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        context.stroke(shape, with: .color(.black.opacity(0.35 * opacity)), lineWidth: 1)
        if stroke.accent {
            // Accents: a white rim and a ">" mark, readable at a glance.
            context.stroke(shape, with: .color(.white.opacity(0.9 * opacity)), lineWidth: 2)
            context.draw(Text(verbatim: ">").font(.system(size: height * 0.8, weight: .black))
                            .foregroundStyle(.white.opacity(opacity)),
                         at: CGPoint(x: rect.minX + height * 0.6, y: center.y))
        }
        if stroke.ornament == .buzz {
            var zigzag = Path()
            let steps = 8
            for i in 0...steps {
                let x = rect.minX + 8 + (rect.width - 16) * CGFloat(i) / CGFloat(steps)
                let point = CGPoint(x: x, y: center.y + (i.isMultiple(of: 2) ? -height : height) * 0.22)
                if i == 0 { zigzag.move(to: point) } else { zigzag.addLine(to: point) }
            }
            context.stroke(zigzag, with: .color(.white.opacity(0.9 * opacity)), lineWidth: 2)
        }
        // Grace notes: small dots in the other lane, just above (i.e. before) the main stroke.
        let graces = stroke.ornament == .flam ? 1 : stroke.ornament == .drag ? 2 : 0
        if graces > 0 {
            let otherX = center.x + (stroke.hand == .left ? geometry.laneWidth : -geometry.laneWidth)
            let graceColor = missed ? Color.gray.opacity(0.4) : stroke.hand.flipped.color.opacity(passed ? 0.25 : 0.95)
            for i in 0..<graces {
                let dot = CGRect(x: otherX - 6, y: center.y - height / 2 - 10 - CGFloat(i) * 13 - 6, width: 12, height: 12)
                context.fill(Path(ellipseIn: dot), with: .color(graceColor))
                context.stroke(Path(ellipseIn: dot), with: .color(.white.opacity(0.6 * opacity)), lineWidth: 1)
            }
        }
    }

    /// A ring bursting at the hit line, the grade rising out of the note's lane, and FAST / SLOW
    /// under it for hits off the center.
    private func drawJudgment(_ event: JudgmentEvent, in context: GraphicsContext, geometry: Geometry, now: Double,
                              showsTitle: Bool) {
        let age = now - event.hostTime
        guard age >= 0, age < GameSession.effectSeconds else { return }
        let progress = age / GameSession.effectSeconds
        let grade = event.judgment.grade
        let laneX = geometry.laneX(event.judgment.note.hand)
        let hitY = geometry.hitY
        let color = grade.color
        // With Reduce Motion the ring and the grade only fade, without growing or drifting.
        let motion = reduceMotion ? 0 : progress
        if grade.keepsCombo {
            let radius = geometry.laneWidth * (0.2 + 0.3 * motion)
            let ring = CGRect(x: laneX - radius, y: hitY - radius * 0.4, width: radius * 2, height: radius * 0.8)
            context.stroke(Path(ellipseIn: ring), with: .color(color.opacity(0.9 * (1 - progress))),
                           lineWidth: grade == .perfect ? 5 : 3)
            drawSparks(for: event.judgment, in: context, at: CGPoint(x: laneX, y: hitY), age: age)
        }
        guard showsTitle else { return }
        // Hits rise from the line; misses stay small just above it, out of the way of the coming notes.
        let drift = CGFloat(motion) * 24
        let titleY = grade.keepsCombo ? hitY - 34 - drift : hitY - 18
        let fade = 1 - progress * progress
        // Labels sit on a dark plate so they stay readable over notes of the same color.
        func label(_ text: Text, at point: CGPoint) {
            let resolved = context.resolve(text)
            let size = resolved.measure(in: CGSize(width: geometry.laneWidth, height: 100))
            let plate = CGRect(x: point.x - size.width / 2 - 6, y: point.y - size.height / 2 - 2,
                               width: size.width + 12, height: size.height + 4)
            context.fill(Path(roundedRect: plate, cornerRadius: plate.height / 2),
                         with: .color(Self.fieldColor.opacity(0.8 * fade)))
            context.draw(resolved, at: point)
        }
        label(Text(grade.title)
                .font(.system(size: grade.keepsCombo ? (large ? 26 : 21) : (large ? 18 : 15), weight: .black,
                              design: .rounded))
                .foregroundStyle(color.opacity(fade)),
              at: CGPoint(x: laneX, y: titleY))
        if grade == .good || grade == .ok, let offset = event.judgment.offsetMs {
            let early = offset < 0
            label(Text(verbatim: early ? "FAST" : "SLOW")
                    .font(.system(size: large ? 13 : 11, weight: .heavy, design: .rounded))
                    .foregroundStyle((early ? Color.cyan : Color.orange).opacity(fade)),
                  at: CGPoint(x: laneX, y: titleY + (large ? 22 : 19)))
        }
    }
}

extension HighwayView {
    /// Sparks flying up out of a Perfect or Good hit and falling back. Each note scatters them its own
    /// way, the same on every frame.
    fileprivate func drawSparks(for judgment: Judgment, in context: GraphicsContext, at origin: CGPoint, age: Double) {
        let count = judgment.grade == .perfect ? 12 : judgment.grade == .good ? 6 : 0
        let life = 0.5
        guard count > 0, !reduceMotion, age < life else { return }
        let fade = 1 - age / life
        let scale: CGFloat = large ? 1.3 : 1
        let seed = Double(judgment.note.cycle * 131 + judgment.note.strokeIndex * 17)
        let colors: [Color] = judgment.grade == .perfect ? [.green, .yellow, .white] : [.teal, .white]
        for i in 0..<count {
            let s = seed + Double(i) * 0.37
            // Upwards, within 70° of vertical.
            let angle = -Double.pi / 2 + (Self.noise(s) - 0.5) * 2.4
            let speed = (140 + 160 * Self.noise(s + 0.11)) * Double(scale)
            let x = origin.x + CGFloat(cos(angle) * speed * age)
            let y = origin.y + CGFloat(sin(angle) * speed * age + 0.5 * 700 * age * age)
            let size = (2.5 + 2.5 * Self.noise(s + 0.23)) * scale
            context.fill(Path(ellipseIn: CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size)),
                         with: .color(colors[i % colors.count].opacity(fade)))
        }
    }

    /// Deterministic pseudo-random value in 0..<1 for effect layouts.
    fileprivate static func noise(_ x: Double) -> Double {
        let v = sin(x * 12.9898 + 78.233) * 43_758.5453
        return v - v.rounded(.down)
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

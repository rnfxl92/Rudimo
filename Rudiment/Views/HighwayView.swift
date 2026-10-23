import SwiftUI
import RudimentAudio

/// Rhythm-game style view: notes fall in an L and an R lane towards a hit line.
/// Drawn with Canvas every display frame from the engine's live playhead, so motion is smooth.
struct HighwayView: View {
    @Environment(PracticeController.self) private var controller
    let rudiment: Rudiment
    var large = false
    /// How far ahead notes are visible, in beats.
    var lookaheadBeats: Double = 2

    var body: some View {
        let flipped = controller.flipped
        TimelineView(.animation(minimumInterval: nil, paused: !controller.isPlaying)) { _ in
            // Read the playhead here, not inside the renderer: Canvas redraws only when its captured
            // inputs change, so a playhead read inside it froze the highway on its first frame.
            let playhead = controller.livePlayhead()
            Canvas { context, size in
                draw(in: context, size: size, playhead: playhead, flipped: flipped)
            }
        }
        .frame(height: large ? 380 : 260)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "노트 하이웨이: \(rudiment.stickingText)"))
    }

    private func draw(in context: GraphicsContext, size: CGSize, playhead: PracticeController.LivePlayhead?,
                      flipped: Bool) {
        let laneWidth = size.width / 2
        let hitY = size.height * 0.82
        let lookahead = lookaheadBeats * Double(Timing.ticksPerBeat)
        let pixelsPerTick = hitY / lookahead

        // While playing, draw the cycles the engine will actually play; otherwise preview this rudiment.
        let cycles: [PracticeController.CyclePreview] = playhead?.cycles
            ?? Array(repeating: .init(rudiment: rudiment, flipped: flipped, isGap: false), count: 4)
        let now = playhead?.tick ?? -Double(Timing.ticksPerBeat)

        // Lanes.
        for (index, hand) in [Hand.left, Hand.right].enumerated() {
            let lane = CGRect(x: CGFloat(index) * laneWidth, y: 0, width: laneWidth, height: size.height)
            context.fill(Path(lane), with: .color(hand.color.opacity(0.07)))
            context.draw(Text(hand.rawValue).font(.system(size: large ? 28 : 22, weight: .heavy, design: .rounded))
                            .foregroundStyle(hand.color.opacity(0.5)),
                         at: CGPoint(x: lane.midX, y: hitY + (size.height - hitY) / 2))
        }
        context.stroke(Path { $0.move(to: CGPoint(x: laneWidth, y: 0)); $0.addLine(to: CGPoint(x: laneWidth, y: size.height)) },
                       with: .color(.secondary.opacity(0.25)), lineWidth: 1)

        func y(_ tick: Double) -> CGFloat { hitY - CGFloat((tick - now) * pixelsPerTick) }

        let noteWidth = laneWidth * 0.62
        var cycleStart = 0.0
        for preview in cycles {
            let length = Double(preview.rudiment.totalTicks)
            if cycleStart > now + lookahead { break }
            if cycleStart + length >= now - lookahead * 0.25 {
                // Gap cycles are dimmed: no click there, keep time yourself.
                if preview.isGap {
                    let top = y(cycleStart + length), bottom = y(cycleStart)
                    context.fill(Path(CGRect(x: 0, y: top, width: size.width, height: bottom - top)),
                                 with: .color(.orange.opacity(0.06)))
                }
                for beat in 0..<preview.rudiment.beats {
                    let lineY = y(cycleStart + Double(beat * Timing.ticksPerBeat))
                    context.stroke(Path { $0.move(to: CGPoint(x: 0, y: lineY)); $0.addLine(to: CGPoint(x: size.width, y: lineY)) },
                                   with: .color(.secondary.opacity(beat == 0 ? 0.45 : 0.18)),
                                   lineWidth: beat == 0 ? 2 : 1)
                }
                for stroke in preview.rudiment.strokes {
                    let tick = cycleStart + Double(stroke.tick)
                    let noteY = y(tick)
                    guard noteY > -30, noteY < size.height + 30 else { continue }
                    let shown = stroke.flipped(preview.flipped)
                    let laneX = (shown.hand == .left ? 0 : laneWidth) + laneWidth / 2
                    drawNote(shown, in: context, center: CGPoint(x: laneX, y: noteY), width: noteWidth,
                             laneWidth: laneWidth, passed: tick < now - 1)
                }
            }
            cycleStart += length
        }

        // Hit line.
        context.stroke(Path { $0.move(to: CGPoint(x: 0, y: hitY)); $0.addLine(to: CGPoint(x: size.width, y: hitY)) },
                       with: .color(.primary.opacity(0.7)), lineWidth: 3)

        if playhead?.isGap == true {
            context.draw(Text(String(localized: "🔇 혼자 템포 유지")).font(.headline).foregroundStyle(.secondary),
                         at: CGPoint(x: size.width / 2, y: 24))
        }
    }

    private func drawNote(_ stroke: Stroke, in context: GraphicsContext, center: CGPoint, width: CGFloat,
                          laneWidth: CGFloat, passed: Bool) {
        let color = stroke.hand.color.opacity(passed ? 0.25 : 1)
        let height: CGFloat = stroke.accent ? 20 : 12
        let rect = CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
        context.fill(Path(roundedRect: rect, cornerRadius: height / 2), with: .color(color))
        if stroke.accent {
            context.draw(Text(">").font(.system(size: 14, weight: .black)).foregroundStyle(.white.opacity(passed ? 0.3 : 1)),
                         at: center)
        }
        if stroke.ornament == .buzz {
            var zigzag = Path()
            let steps = 6
            for i in 0...steps {
                let x = rect.minX + rect.width * CGFloat(i) / CGFloat(steps)
                let point = CGPoint(x: x, y: center.y + (i.isMultiple(of: 2) ? -height : height) * 0.6)
                if i == 0 { zigzag.move(to: point) } else { zigzag.addLine(to: point) }
            }
            context.stroke(zigzag, with: .color(color), lineWidth: 2)
        }
        // Grace notes: small dots in the other lane, just above (i.e. before) the main stroke.
        let graces = stroke.ornament == .flam ? 1 : stroke.ornament == .drag ? 2 : 0
        if graces > 0 {
            let otherX = center.x + (stroke.hand == .left ? laneWidth : -laneWidth)
            let graceColor = stroke.hand.flipped.color.opacity(passed ? 0.2 : 0.8)
            for i in 0..<graces {
                let dot = CGRect(x: otherX - 5, y: center.y - 14 - CGFloat(i) * 11 - 5, width: 10, height: 10)
                context.fill(Path(ellipseIn: dot), with: .color(graceColor))
            }
        }
    }
}

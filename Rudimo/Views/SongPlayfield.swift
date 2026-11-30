import SwiftUI
import RudimoAudio

struct SongPlayfield: View {
    let game: SongPerformance
    let chart: SongChart
    let onTap: (Hand, TimeInterval) -> Void

    static let mint = Color(red: 0.40, green: 0.94, blue: 0.84)
    static let apricot = Color(red: 1, green: 0.64, blue: 0.43)
    private let panel = Color(red: 0.08, green: 0.11, blue: 0.17)

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > geometry.size.height * 1.45
            let beat = chart.beat(at: game.elapsed)
            let layout = wide ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 12))
            layout {
                VStack(spacing: 4) {
                    if game.take == .firstCount {
                        FirstCountCoachView(cue: FirstCountTutorial.cue(at: game.elapsed, nextNote: game.nextNote, in: chart))
                    }
                    PixelBandView(beat: beat, lastHand: game.lastHand, hitAge: game.elapsed - game.lastHitTime,
                                  take: game.take.number)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay { feedback(beat: beat) }
                        .clipped()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(spacing: wide ? 8 : 12) {
                    patternLabel
                    sticking
                    highway
                        .frame(maxHeight: wide ? .infinity : 110)
                    pads
                        .frame(height: max(60, min(134, geometry.size.height * (wide ? 0.25 : 0.18))))
                }
                .frame(maxWidth: .infinity)
                .frame(height: wide ? nil : max(200, min(318, geometry.size.height * 0.49)))
            }
        }
        .background {
            KeyboardPads(isActive: true, onTap: onTap).frame(width: 0, height: 0)
        }
    }

    @ViewBuilder private func feedback(beat: Double) -> some View {
        if beat < 0 {
            Text(verbatim: "\(min(4, max(1, Int(ceil(-beat)))))")
                .font(.system(size: 58, weight: .black, design: .monospaced))
                .foregroundStyle(.white)
                .shadow(color: .black, radius: 0, x: 3, y: 3)
        } else if let grade = game.lastGrade, game.elapsed - game.judgmentTime < 0.48 {
            Text(grade.title)
                .font(.system(.headline, design: .monospaced, weight: .black))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .foregroundStyle(grade.keepsCombo ? Self.mint : Self.apricot)
                .background(.black.opacity(0.85))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(8)
        }
    }

    private var patternLabel: some View {
        HStack {
            Text(verbatim: chart.notes[min(game.nextNote, chart.notes.count - 1)].pattern)
                .font(.system(.subheadline, design: .monospaced, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 4)
            Text(verbatim: "×\(game.score.combo)")
                .font(.system(.headline, design: .monospaced, weight: .heavy))
                .foregroundStyle(Self.mint)
                .accessibilityLabel(String(localized: "콤보"))
                .accessibilityValue(Text(game.score.combo, format: .number))
        }
    }

    /// Page longer rolls by sticking group so each hand and accent stays legible on a phone.
    private var sticking: some View {
        let note = chart.notes[min(game.nextNote, chart.notes.count - 1)]
        let phrase = note.rudiment.strokes.prefix(note.strokeCount)
        let activeIndex = phrase.firstIndex { $0.tick == note.stroke.tick } ?? 0
        let groupCount = (phrase.count + 8) / 9
        let groupSize = (phrase.count + groupCount - 1) / groupCount
        let groupStart = (activeIndex / groupSize) * groupSize
        return HStack(spacing: 4) {
            ForEach(groupStart..<min(groupStart + groupSize, phrase.count), id: \.self) { index in
                let stroke = phrase[index]
                let color = stroke.hand == .left ? Self.mint : Self.apricot
                let active = index == activeIndex && game.nextNote < chart.notes.count
                Text(verbatim: Rudiment.stickingToken(stroke))
                    .font(.system(.caption, design: .monospaced, weight: .bold))
                    .foregroundStyle(active ? .black : color)
                    .frame(maxWidth: .infinity).padding(.vertical, 3)
                    .background(active ? color : color.opacity(0.12))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: phrase.map(Rudiment.stickingToken).joined(separator: " ")))
    }

    /// Both lanes scroll towards the same fixed strike line. Shape, row and label identify the hand.
    private var highway: some View {
        Canvas { context, size in
            let target: CGFloat = 38
            let secondsAhead = chart.initialBeatDuration * (size.width < 500 ? 3 : 4)
            let speed = (size.width - target - 12) / secondsAhead
            let side = min(22, max(12, speed * 0.09))
            for (row, hand) in [Hand.left, .right].enumerated() {
                let y = size.height * (row == 0 ? 0.28 : 0.73)
                context.fill(Path(CGRect(x: target, y: y - 1, width: size.width - target, height: 2)),
                             with: .color(.white.opacity(0.16)))
                let text = Text(verbatim: hand.rawValue).font(.system(size: 15, weight: .black, design: .monospaced))
                context.draw(text.foregroundStyle(hand == .left ? Self.mint : Self.apricot),
                             at: CGPoint(x: 13, y: y))
            }
            context.fill(Path(CGRect(x: target - 1, y: 0, width: 3, height: size.height)),
                         with: .color(.white.opacity(0.9)))
            for index in game.firstVisible..<chart.notes.count {
                let note = chart.notes[index]
                let distance = Double(note.millisecond) / 1000 - game.elapsed
                if distance > secondsAhead + 0.15 { break }
                if game.playedNotes.contains(index) { continue }
                let x = target + distance * speed
                if x < target - 18 { continue }
                let left = note.stroke.hand == .left
                let y = size.height * (left ? 0.28 : 0.73)
                let rect = CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side)
                let color = left ? Self.mint : Self.apricot
                let radius = left ? 0 : side / 2
                context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(color))
                if note.stroke.accent {
                    context.fill(Path(CGRect(x: x - 4, y: rect.minY - 5, width: 8, height: 3)), with: .color(.white))
                }
                if note.stroke.ornament == .flam {
                    context.fill(Path(CGRect(x: rect.minX - 5, y: y - 3, width: 3, height: 6)), with: .color(color))
                }
            }
        }
        .background(panel)
        .accessibilityHidden(true)
    }

    private var pads: some View {
        ZStack {
            HStack(spacing: 10) {
                ForEach([Hand.left, .right], id: \.self) { hand in
                    let color = hand == .left ? Self.mint : Self.apricot
                    let struck = game.lastHand == hand && game.elapsed - game.lastHitTime < 0.12
                    Text(verbatim: hand.rawValue)
                        .font(.system(size: 34, weight: .black, design: .monospaced))
                        .foregroundStyle(struck ? .black : color)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(struck ? color : color.opacity(0.14))
                        .overlay(alignment: .bottom) { Rectangle().fill(color).frame(height: 4) }
                }
            }
            TouchCaptureView(onTap: onTap)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "드럼 패드. 왼쪽 절반은 왼손, 오른쪽 절반은 오른손"))
        .accessibilityAddTraits(.allowsDirectInteraction)
    }
}

import SwiftUI
import RudimoAudio

struct SongPlayfield: View {
    let game: SongPerformance
    let chart: SongChart
    let onTap: (Hand, TimeInterval) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    static let mint = Color(red: 0.40, green: 0.94, blue: 0.84)
    static let apricot = Color(red: 1, green: 0.64, blue: 0.43)

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let gap: CGFloat = size.height < 400 ? 6 : 10
            let artHeight = min(104, size.height * 0.15, size.width * 0.16)
            let beat = chart.beat(at: game.elapsed)
            let sidebar = size.width > size.height && (size.height < 340 || textSize.isAccessibilitySize)
            let layout = sidebar ? AnyLayout(HStackLayout(alignment: .top, spacing: gap)) : AnyLayout(VStackLayout(spacing: gap))
            let artSize = CGSize(width: min(size.width * 0.28, artHeight * 2), height: artHeight)
            let info = stageInfo(beat: beat, artSize: artSize, sidebar: sidebar, gap: gap)
            layout {
                if sidebar {
                    info.frame(width: min(220, size.width * 0.27))
                } else if textSize.isAccessibilitySize {
                    info.frame(height: min(160, size.height * 0.18))
                } else {
                    info
                }
                VStack(spacing: gap) {
                    SongNoteHighway(chart: chart, elapsed: game.elapsed, beat: beat, firstVisible: game.firstVisible,
                                    playedNotes: game.playedNotes, strikes: game.recentStrikes)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityIdentifier("song-note-highway")
                    pads.frame(height: max(48, min(104, size.height * 0.14)))
                }
            }
        }
        .background {
            KeyboardPads(isActive: true, onTap: onTap).frame(width: 0, height: 0)
        }
    }

    private func stageInfo(beat: Double, artSize: CGSize, sidebar: Bool, gap: CGFloat) -> some View {
        let strike = game.recentStrikes.last
        let layout = sidebar ? AnyLayout(VStackLayout(alignment: .leading, spacing: gap)) : AnyLayout(HStackLayout(spacing: gap))
        let instructions = VStack(alignment: .leading, spacing: 4) {
            if game.take == .firstCount {
                FirstCountCoachView(cue: FirstCountTutorial.cue(at: game.elapsed, nextNote: game.nextNote, in: chart))
            }
            patternLabel
            sticking
        }
        return layout {
            PixelBandView(beat: beat, lastHand: strike?.hand, hitAge: game.elapsed - (strike?.time ?? -.infinity),
                          take: game.take.number)
                .frame(width: artSize.width, height: artSize.height)
                .overlay { feedback(beat: beat, height: artSize.height) }
                .clipped()
            if sidebar || textSize.isAccessibilitySize {
                ScrollView { instructions }
            } else {
                instructions
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func feedback(beat: Double, height: CGFloat) -> some View {
        if beat < 0 {
            Text(verbatim: "\(min(4, max(1, Int(ceil(-beat)))))")
                .font(.system(size: min(48, height * 0.75), weight: .black, design: .monospaced))
                .foregroundStyle(.white)
                .shadow(color: .black, radius: 0, x: 3, y: 3)
        } else if let grade = game.lastGrade, game.elapsed - game.judgmentTime < 0.48 {
            Text(grade.title)
                .font(.system(.caption, design: .monospaced, weight: .black))
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 5).padding(.vertical, 2)
                .foregroundStyle(grade.keepsCombo ? Self.mint : Self.apricot)
                .background(.black.opacity(0.85))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(3)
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
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(active ? .black : color)
                    .frame(maxWidth: .infinity).padding(.vertical, 3)
                    .background(active ? color : color.opacity(0.12))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: phrase.map(Rudiment.stickingToken).joined(separator: " ")))
    }

    private var pads: some View {
        ZStack {
            HStack(spacing: 0) {
                ForEach([Hand.left, .right], id: \.self) { hand in
                    let color = hand == .left ? Self.mint : Self.apricot
                    let struck = game.recentStrikes.contains { $0.hand == hand && game.elapsed - $0.time < 0.12 }
                    Text(verbatim: hand.rawValue)
                        .font(.system(size: 34, weight: .black, design: .monospaced))
                        .foregroundStyle(struck ? .black : color)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(struck ? color : color.opacity(0.14))
                        .overlay(alignment: .bottom) { Rectangle().fill(color).frame(height: 4) }
                }
            }
            Rectangle().fill(.black.opacity(0.5)).frame(width: 2)
            TouchCaptureView(onTap: onTap)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "드럼 패드. 왼쪽 절반은 왼손, 오른쪽 절반은 오른손"))
        .accessibilityAddTraits(.allowsDirectInteraction)
    }
}

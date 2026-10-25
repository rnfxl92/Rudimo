import SwiftUI
import RudimoAudio

/// Edits the metronome's accent on each beat: the bar length, a bar per beat that steps through the
/// levels when tapped, and a few common presets.
struct ClickAccentsEditor: View {
    @Binding var accents: ClickAccents

    /// A bar that follows the rudiment is as long as its cycle, and a custom one runs up to eight
    /// beats, so every level that can sound stays on screen.
    private var shownBeats: Int { accents.barBeats == 0 ? ClickAccents.maxBeats : accents.barBeats }

    var body: some View {
        Form {
            Section {
                Picker(String(localized: "마디 길이"), selection: $accents.barBeats) {
                    ForEach(ClickAccents.barChoices, id: \.self) { beats in
                        Text(Self.barTitle(beats)).tag(beats)
                    }
                }
            } footer: {
                Text(String(localized: "패턴 길이를 고르면 루디먼트가 한 번 돌 때마다 마디가 새로 시작돼요. 짧은 패턴은 앞쪽 박만 써요."))
            }

            Section {
                // More than four beats take two rows, so every bar stays a comfortable tap target on a
                // narrow phone (eight in a row left about 30 points each).
                let columns = shownBeats <= 4 ? shownBeats : (shownBeats + 1) / 2
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 12) {
                    ForEach(0..<shownBeats, id: \.self) { beat in
                        AccentBeatCell(beat: beat, level: accents[beat], barHeight: shownBeats <= 4 ? 88 : 64) {
                            accents[beat] = accents[beat].next
                        }
                    }
                }
                .padding(.vertical, 6)
            } header: {
                Text(String(localized: "박 강세"))
            } footer: {
                Text(String(localized: "박을 누를 때마다 강 → 보통 → 약 → 무음 순서로 바뀌어요. 무음인 박은 서브디비전도 쉬어요."))
            }

            Section(String(localized: "빠른 설정")) {
                preset(String(localized: "첫 박만 강하게"), [.strong])
                preset(String(localized: "모두 같게"), [.normal])
                preset(String(localized: "2 · 4박 강하게"), [.normal, .strong, .normal, .strong, .normal, .strong, .normal, .strong])
                preset(String(localized: "첫 박만 소리"), [.strong] + Array(repeating: .mute, count: ClickAccents.maxBeats - 1))
            }
        }
        .navigationTitle(String(localized: "박 강세"))
        .navigationBarTitleDisplayMode(.inline)
    }

    static func barTitle(_ beats: Int) -> String {
        beats == 0 ? String(localized: "패턴 길이") : String(localized: "\(beats)박")
    }

    private func preset(_ title: String, _ levels: [ClickLevel]) -> some View {
        Button(title) { accents = ClickAccents(barBeats: accents.barBeats, levels: levels) }
    }
}

/// One beat: a bar as tall as the click is loud (crossed out when muted) over the beat number.
private struct AccentBeatCell: View {
    let beat: Int
    let level: ClickLevel
    var barHeight: CGFloat = 88
    let action: () -> Void

    private var fraction: CGFloat {
        switch level {
        case .strong: 1
        case .normal: 0.62
        case .soft: 0.32
        case .mute: 0
        }
    }

    var body: some View {
        let levelTitle = level.title
        Button(action: action) {
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.secondary.opacity(0.12))
                    .overlay(alignment: .bottom) {
                        GeometryReader { geo in
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(level == .strong ? Color.accentColor : Color.accentColor.opacity(0.55))
                                    .frame(height: geo.size.height * fraction)
                            }
                        }
                    }
                    .overlay {
                        if level == .mute {
                            Image(systemName: "speaker.slash")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(height: barHeight)
                Text(verbatim: "\(beat + 1)")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.15), value: level)
        .accessibilityLabel(String(localized: "\(beat + 1)박: \(levelTitle)"))
        .accessibilityHint(String(localized: "누르면 다음 강세로 바뀌어요"))
    }
}

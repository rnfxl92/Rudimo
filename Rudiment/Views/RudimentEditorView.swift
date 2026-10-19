import SwiftUI
import RudimentAudio

struct RudimentEditorView: View {
    @Environment(UserLibrary.self) private var library
    @Environment(PracticeController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var model: RudimentEditorModel
    @State private var tool: EditorTool = .right

    init(original: Rudiment?) {
        _model = State(initialValue: RudimentEditorModel(rudiment: original))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(String(localized: "이름"), text: $model.name)
                    Stepper(value: Binding(get: { model.beats },
                                           set: { model.resize(beats: $0, subdivision: model.subdivision) }),
                            in: 1...8) {
                        LabeledContent(String(localized: "길이"), value: String(localized: "\(model.beats)박"))
                    }
                    Picker(String(localized: "음표 단위"), selection: Binding(get: { model.subdivision },
                                                      set: { model.resize(beats: model.beats, subdivision: $0) })) {
                        ForEach(RudimentEditorModel.subdivisions, id: \.value) { item in
                            Text(item.title).tag(item.value)
                        }
                        if !RudimentEditorModel.subdivisions.contains(where: { $0.value == model.subdivision }) {
                            Text(String(localized: "\(model.subdivision)분할")).tag(model.subdivision)
                        }
                    }
                    Stepper(value: $model.defaultTempo, in: 20...240, step: 5) {
                        LabeledContent(String(localized: "기본 템포"), value: "\(model.defaultTempo) BPM")
                    }
                }

                Section {
                    toolPalette
                    grid
                    HStack {
                        Button(String(localized: "RLRL 채우기")) { model.fillAlternating() }
                        Spacer()
                        Button(String(localized: "앞 절반 반전 복사")) { model.mirrorFirstHalf() }
                        Spacer()
                        Button(String(localized: "지우기"), role: .destructive) { model.clear() }
                    }
                    .buttonStyle(.borderless)
                    .font(.subheadline)
                } header: {
                    Text(String(localized: "패턴"))
                } footer: {
                    Text(String(localized: "도구를 고른 뒤 칸을 누르세요. 같은 손을 다시 누르면 지워지고, 악센트·플램·드래그·버즈는 켜고 끌 수 있습니다."))
                }

                Section(String(localized: "미리보기")) {
                    if model.hasNotes {
                        NotationView(rudiment: model.makeRudiment(), large: horizontalSizeClass == .regular)
                            .padding(.vertical, 8)
                        Text(model.makeRudiment().stickingText)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    } else {
                        Text(String(localized: "아직 음표가 없습니다."))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(library.customRudiments.contains { $0.id == model.id } ? String(localized: "루디먼트 편집") : String(localized: "새 루디먼트"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "취소")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "저장")) {
                        let rudiment = model.makeRudiment()
                        library.saveCustom(rudiment)
                        controller.selectedID = rudiment.id
                        controller.rudimentDidChange(id: rudiment.id)
                        dismiss()
                    }
                    .disabled(!model.hasNotes)
                }
            }
        }
    }

    private var toolPalette: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(EditorTool.allCases) { item in
                    Button {
                        tool = item
                    } label: {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(toolColor(item))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(tool == item ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.1),
                                        in: Capsule())
                            .overlay(Capsule().strokeBorder(tool == item ? Color.accentColor : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func toolColor(_ tool: EditorTool) -> Color {
        switch tool {
        case .right: Hand.right.color
        case .left: Hand.left.color
        default: .primary
        }
    }

    private var grid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: model.subdivision)
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(0..<model.beats, id: \.self) { beat in
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "\(beat + 1)박"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: columns, spacing: 4) {
                        ForEach(0..<model.subdivision, id: \.self) { slot in
                            cellButton(index: beat * model.subdivision + slot)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func cellButton(index: Int) -> some View {
        let cell = model.cells[index]
        return Button {
            model.apply(tool, at: index)
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(cell.hand.map { $0.color.opacity(0.15) } ?? Color.secondary.opacity(0.08))
                if let hand = cell.hand {
                    StrokeGlyph(stroke: Stroke(tick: 0, hand: hand, accent: cell.accent, ornament: cell.ornament),
                                size: model.subdivision >= 6 ? 15 : 20)
                } else {
                    Text("·").foregroundStyle(.tertiary)
                }
            }
            .frame(minHeight: 58)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(cell.hand.map { ($0 == .right ? String(localized: "오른손") : String(localized: "왼손")) + (cell.accent ? String(localized: " 악센트") : "") } ?? String(localized: "쉼표"))
    }
}

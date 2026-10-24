import SwiftUI
import RudimentAudio

/// Detail screen for a routine: the step list, the rudiment being played, and the transport.
struct RoutineView: View {
    @Environment(PracticeController.self) private var controller
    @Environment(UserLibrary.self) private var library
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let routine: Routine
    @Binding var sheet: SheetKind?

    @State private var width: CGFloat = 0

    /// The roomy layout needs the width, not just a regular size class: next to an open sidebar on an
    /// iPad mini or an unfolded phone the detail column is about as narrow as a phone screen.
    private var isRegular: Bool { horizontalSizeClass == .regular && width >= Self.wideLayoutWidth }
    private static var wideLayoutWidth: CGFloat { PracticeView.wideLayoutWidth }

    /// Step the engine is on, from the audible bar (nil when stopped or counting in).
    private var currentStep: Int? {
        guard controller.isPlaying, let bar = controller.playback.bar, bar.routineStep >= 0 else { return nil }
        return bar.routineStep
    }

    var body: some View {
        @Bindable var controller = controller
        ScrollView {
            VStack(alignment: .leading, spacing: isRegular ? 24 : 16) {
                header
                if let done = controller.completedRoutine, done.id == routine.id {
                    Label(String(localized: "루틴을 완주했어요! +\(Leveling.routineXP) XP"), systemImage: "checkmark.seal.fill")
                        .font(.headline)
                        .foregroundStyle(.green)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                }
                nowPlaying
                Stepper(value: $controller.settings.routineTempoPercent, in: 50...150, step: 5) {
                    LabeledContent(String(localized: "템포 배율"), value: "\(controller.settings.routineTempoPercent)%")
                }
                .disabled(controller.isPlaying)
                .padding(.horizontal, 4)
                steps
            }
            .padding(isRegular ? 28 : 16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            TransportBar(large: isRegular)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle(routine.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    sheet = .routineEditor(routine.isBuiltIn ? copy(of: routine) : routine)
                } label: {
                    Label(routine.isBuiltIn ? String(localized: "복사해서 편집") : String(localized: "편집"), systemImage: "pencil")
                }
            }
        }
        .onDisappear {
            if controller.completedRoutine?.id == routine.id { controller.completedRoutine = nil }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(routine.name)
                .font(isRegular ? .largeTitle.bold() : .title2.bold())
            if !routine.detail.isEmpty {
                Text(routine.detail).foregroundStyle(.secondary)
            }
            let seconds = routine.duration(using: library.rudiment(id:), tempoPercent: controller.settings.routineTempoPercent)
            Label(String(localized: "\(routine.steps.count)단계 · 약 \(max(1, Int((seconds / 60).rounded())))분"), systemImage: "clock")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var nowPlaying: some View {
        let index = currentStep ?? 0
        if routine.steps.indices.contains(index), let rudiment = library.rudiment(id: routine.steps[index].rudimentID) {
            let playback = controller.playback
            let isThis = controller.isPlaying && playback.rudimentID == rudiment.id && playback.bar?.isCountIn == false
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(controller.isPlaying ? String(localized: "지금: \(rudiment.displayName)") : String(localized: "첫 단계: \(rudiment.displayName)"))
                        .font(.headline)
                    Spacer()
                    if playback.bar?.isGap == true {
                        Label(String(localized: "혼자 유지"), systemImage: "speaker.slash").font(.caption).foregroundStyle(.orange)
                    }
                    if playback.bar?.isCountIn == true {
                        Text(String(localized: "카운트인")).font(.caption).foregroundStyle(.tint)
                    }
                }
                NotationStylePicker()
                RudimentNotation(rudiment: rudiment, playheadTick: isThis ? playback.tick : nil, large: isRegular)
            }
            .padding(isRegular ? 24 : 16)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
        }
    }

    private var steps: some View {
        VStack(spacing: 8) {
            ForEach(Array(routine.steps.enumerated()), id: \.element.id) { index, step in
                let rudiment = library.rudiment(id: step.rudimentID)
                let isCurrent = currentStep == index
                HStack(spacing: 12) {
                    Text("\(index + 1)")
                        .font(.headline.monospacedDigit())
                        .frame(width: 28)
                        .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(rudiment?.displayName ?? String(localized: "삭제된 루디먼트"))
                            .font(.body.weight(isCurrent ? .semibold : .regular))
                        Text(String(localized: "\(step.cycles)회 · \(controller.scaledBPM(step.bpm)) BPM"))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if isCurrent, let bar = controller.playback.bar {
                        Text("\(bar.cycleInStep + 1)/\(step.cycles)")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.tint)
                    } else if let current = currentStep, index < current {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }
                .padding(12)
                .background(isCurrent ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func copy(of routine: Routine) -> Routine {
        var copy = routine
        copy.id = "custom.\(UUID().uuidString)"
        copy.name = routine.name + String(localized: " (사본)")
        copy.steps = routine.steps.map { RoutineStep(rudimentID: $0.rudimentID, cycles: $0.cycles, bpm: $0.bpm) }
        return copy
    }
}

struct RoutineEditorView: View {
    @Environment(UserLibrary.self) private var library
    @Environment(PracticeController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    @State private var routine: Routine

    init(original: Routine?) {
        _routine = State(initialValue: original ?? Routine(
            id: "custom.\(UUID().uuidString)", name: "", steps: [
                RoutineStep(rudimentID: RudimentLibrary.all[0].id, cycles: 8, bpm: 80),
            ]))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(String(localized: "이름"), text: $routine.name)
                    TextField(String(localized: "설명 (선택)"), text: $routine.detail)
                }
                Section {
                    ForEach($routine.steps) { $step in
                        VStack(alignment: .leading, spacing: 8) {
                            Picker(String(localized: "루디먼트"), selection: $step.rudimentID) {
                                ForEach(RudimentCategory.allCases) { category in
                                    let items = library.allRudiments.filter { $0.category == category }
                                    if !items.isEmpty {
                                        Section(category.title) {
                                            ForEach(items) { Text($0.displayName).tag($0.id) }
                                        }
                                    }
                                }
                            }
                            Stepper(value: $step.cycles, in: 1...64) {
                                LabeledContent(String(localized: "반복"), value: String(localized: "\(step.cycles)회"))
                            }
                            Stepper(value: $step.bpm, in: 20...240, step: 5) {
                                LabeledContent(String(localized: "템포"), value: "\(step.bpm) BPM")
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { routine.steps.remove(atOffsets: $0) }
                    .onMove { routine.steps.move(fromOffsets: $0, toOffset: $1) }
                    Button {
                        let last = routine.steps.last
                        routine.steps.append(RoutineStep(rudimentID: last?.rudimentID ?? RudimentLibrary.all[0].id,
                                                         cycles: last?.cycles ?? 8, bpm: last?.bpm ?? 80))
                    } label: {
                        Label(String(localized: "단계 추가"), systemImage: "plus.circle")
                    }
                } header: {
                    Text(String(localized: "단계"))
                } footer: {
                    let seconds = routine.duration(using: library.rudiment(id:))
                    Text(String(localized: "약 \(max(1, Int((seconds / 60).rounded())))분 · 순서를 바꾸려면 편집을 누르세요."))
                }
                if library.customRoutines.contains(where: { $0.id == routine.id }) {
                    Section {
                        Button(String(localized: "루틴 삭제"), role: .destructive) {
                            if controller.selectedRoutine?.id == routine.id {
                                controller.selectedID = RudimentLibrary.all.first?.id
                            }
                            library.deleteRoutine(id: routine.id)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(library.customRoutines.contains { $0.id == routine.id } ? String(localized: "루틴 편집") : String(localized: "새 루틴"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "취소")) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    EditButton()
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "저장")) {
                        var saved = routine
                        let trimmed = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        saved.name = trimmed.isEmpty ? String(localized: "내 루틴") : trimmed
                        library.saveRoutine(saved)
                        controller.selectedID = saved.selectionKey
                        controller.routineDidChange(id: saved.id)
                        dismiss()
                    }
                    .disabled(routine.steps.isEmpty)
                }
            }
        }
    }
}

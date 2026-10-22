import SwiftUI
import RudimentAudio

@main
struct RudimentApp: App {
    @State private var library: UserLibrary
    @State private var controller: PracticeController
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let library = UserLibrary()
        _library = State(initialValue: library)
        _controller = State(initialValue: PracticeController(library: library))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(library)
                .environment(controller)
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                PracticeReminder.reschedule(settings: controller.settings, library: library)
            } else if scenePhase == .background {
                controller.checkpoint()
                library.waitForPendingWrites()
            }
        }
    }
}

enum SheetKind: Identifiable {
    case settings
    case stats
    case legend
    case progress
    case editor(Rudiment?)
    case routineEditor(Routine?)

    var id: String {
        switch self {
        case .settings: "settings"
        case .stats: "stats"
        case .legend: "legend"
        case .progress: "progress"
        case .editor(let rudiment): "editor-\(rudiment?.id ?? "new")"
        case .routineEditor(let routine): "routine-\(routine?.id ?? "new")"
        }
    }
}

struct ContentView: View {
    @Environment(PracticeController.self) private var controller
    @Environment(UserLibrary.self) private var library
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var preferredColumn = NavigationSplitViewColumn.sidebar
    @State private var sheet: SheetKind?

    var body: some View {
        @Bindable var controller = controller
        NavigationSplitView(columnVisibility: $columnVisibility, preferredCompactColumn: $preferredColumn) {
            LibraryView(selection: $controller.selectedID, sheet: $sheet)
                .navigationSplitViewColumnWidth(min: 280, ideal: 330, max: 420)
        } detail: {
            if let routine = controller.selectedRoutine {
                RoutineView(routine: routine, sheet: $sheet)
            } else {
                PracticeView(sheet: $sheet)
            }
        }
        .overlay(alignment: .top) {
            CelebrationBanner()
                .animation(.spring(duration: 0.35), value: library.celebrations.first?.id)
        }
        .alert(String(localized: "오디오 오류"), isPresented: Binding(get: { controller.audioError != nil },
                                              set: { if !$0 { controller.audioError = nil } })) {
            Button(String(localized: "확인"), role: .cancel) {}
        } message: {
            Text(controller.audioError ?? "")
        }
        .sheet(item: $sheet) { kind in
            switch kind {
            case .settings: SettingsView()
            case .stats: StatsView()
            case .legend: NavigationStack { LegendView() }
            case .progress: ProgressScreen()
            case .editor(let rudiment): RudimentEditorView(original: rudiment)
            case .routineEditor(let routine): RoutineEditorView(original: routine)
            }
        }
    }
}

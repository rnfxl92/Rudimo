import SwiftUI
import RudimoAudio

@main
struct RudimoApp: App {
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
                if library.retryLoadIfBlocked() { controller.libraryDidLoad() }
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
    @State private var showsSongStage = false

    var body: some View {
        @Bindable var controller = controller
        NavigationSplitView(columnVisibility: $columnVisibility, preferredCompactColumn: $preferredColumn) {
            LibraryView(selection: $controller.selectedID, sheet: $sheet, openSongStage: openSongStage)
                .navigationSplitViewColumnWidth(min: 280, ideal: 330, max: 420)
        } detail: {
            if let routine = controller.selectedRoutine {
                RoutineView(routine: routine, sheet: $sheet)
            } else {
                PracticeView(sheet: $sheet, openSongStage: openSongStage)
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
        .alert(String(localized: "기록을 불러오지 못했어요"),
               isPresented: Binding(get: { library.showsUnreadableDataWarning },
                                    set: { if !$0 { library.showsUnreadableDataWarning = false } })) {
            Button(String(localized: "확인"), role: .cancel) {}
        } message: {
            Text(String(localized: "저장된 연습 기록을 읽을 수 없어요. 기존 기록을 지키기 위해 이번 실행에서는 아무것도 저장하지 않아요. 앱을 완전히 종료한 뒤 다시 열어 주세요."))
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
        .fullScreenCover(isPresented: $showsSongStage) { SongStageView(library: library) }
    }

    private func openSongStage() {
        controller.stop()
        showsSongStage = true
    }
}

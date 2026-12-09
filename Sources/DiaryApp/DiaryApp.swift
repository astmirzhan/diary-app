import SwiftUI
import DiaryAI
import DiaryCore

@main
struct DiaryApp: App {
    @StateObject private var model: AppModel
    @StateObject private var modelController: ModelController
    private let capture: QuickCapturePanel
    private let hotKey: HotKey

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
        let (model, modelController) = AppComposition.make()
        _model = StateObject(wrappedValue: model)
        _modelController = StateObject(wrappedValue: modelController)
        // Registered at launch so ⌥⌘N works before any window appears.
        let capture = QuickCapturePanel(model: model)
        self.capture = capture
        hotKey = HotKey(keyCode: HotKey.defaultKeyCode, modifiers: HotKey.defaultModifiers) {
            Task { @MainActor in capture.toggle() }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(modelController)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 980, height: 640)

        MenuBarExtra("Diary", systemImage: "book") {
            Button("Quick note") { capture.show() }
                .keyboardShortcut("n", modifiers: [.option, .command])
            if !hotKey.isRegistered {
                Text("⌥⌘N is taken")
            }
            Divider()
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
    }
}

/// Builds the real storage, migration and extraction stack.
@MainActor
enum AppComposition {
    static func make() -> (AppModel, ModelController) {
        let paths = SpacePaths(root: storageRoot())
        migrateLegacyEntries(into: paths)
        let downloader = ModelDownloader()
        let (extractor, version, policy) = ModelController.initialExtractor(downloader)
        let coordinator = ExtractionCoordinator(
            paths: paths, extractor: extractor, extractorVersion: version, policy: policy
        )
        let model = AppModel(repository: FileNoteRepository(paths: paths), coordinator: coordinator)
        model.graphView = { _ in AnyView(GraphScreen()) }
        let controller = ModelController(downloader: downloader, coordinator: coordinator) { [weak model] in
            model?.refreshFromDisk(force: true)
        }
        return (model, controller)
    }

    /// `DIARY_ROOT` overrides the storage folder (development and manual checks).
    private static func storageRoot() -> URL {
        if let override = ProcessInfo.processInfo.environment["DIARY_ROOT"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return SpacePaths.defaultRoot()
    }

    /// Old single-space entries live in `<root>/entries`; they are copied into Personal days once.
    private static func migrateLegacyEntries(into paths: SpacePaths) {
        let legacy = paths.root.appendingPathComponent("entries", isDirectory: true)
        guard FileManager.default.fileExists(atPath: legacy.path) else { return }
        _ = try? LegacyMigration.migrateReporting(legacyEntries: legacy, into: paths)
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
        } detail: {
            detail.pageBackground()
        }
        .tint(Theme.accent)
        .toolbarBackground(Theme.background, for: .windowToolbar)
        .alert("Error", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) { Button("OK") { model.errorMessage = nil } } message: { Text(model.errorMessage ?? "") }
    }

    @ViewBuilder private var detail: some View {
        switch model.section {
        case .today: TodayView().id("\(model.todayKey)-\(model.todayToken)")
        case .newNote: NewNoteView().id(model.newNoteToken)
        case .notes: NotesListView()
        case .graph: model.graphView(model.space)
        case .search: SearchView()
        }
    }
}

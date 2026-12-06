import SwiftUI
import DiaryCore

@main
struct DiaryApp: App {
    @StateObject private var model = AppModel.sample()
    @State private var capture: QuickCapturePanel?
    @State private var hotKey: HotKey?

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onAppear { registerHotKey() }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 980, height: 640)

        MenuBarExtra("Diary", systemImage: "book") {
            Button("Quick note") { capture?.show() }
                .keyboardShortcut("n", modifiers: [.option, .command])
            Divider()
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
    }

    private func registerHotKey() {
        guard hotKey == nil else { return }
        let panel = QuickCapturePanel(model: model)
        capture = panel
        hotKey = HotKey(keyCode: HotKey.defaultKeyCode, modifiers: HotKey.defaultModifiers) {
            Task { @MainActor in panel.toggle() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            detail
        }
        .alert("Error", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) { Button("OK") { model.errorMessage = nil } } message: { Text(model.errorMessage ?? "") }
    }

    @ViewBuilder private var detail: some View {
        switch model.section {
        case .today: TodayView().id(model.space)
        case .newNote: NewNoteView().id(model.newNoteToken)
        case .notes: NotesListView()
        case .graph: model.graphView(model.space)
        case .search: SearchView()
        }
    }
}

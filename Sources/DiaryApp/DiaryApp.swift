import SwiftUI
import DiaryCore

@main
struct DiaryApp: App {
    @StateObject private var model = AppModel.sample()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 980, height: 640)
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
        case .newNote: NewNoteView().id(model.space)
        case .notes: NotesListView()
        case .graph: model.graphView(model.space)
        case .search: SearchView()
        }
    }
}

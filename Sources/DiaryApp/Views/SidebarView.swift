import SwiftUI
import DiaryCore

struct SidebarView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var modelController: ModelController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Space", selection: $model.space) {
                Text("Personal").tag(Space.personal)
                Text("Knowledge").tag(Space.knowledge)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 10)
            .padding(.top, 8)

            List(selection: Binding(get: { model.section }, set: { if let s = $0 { model.section = s } })) {
                ForEach(items, id: \.1) { title, section, icon in
                    Label(title, systemImage: icon).tag(section)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if section == .newNote { model.startNewNote() } else { model.section = section }
                        }
                }
            }
            .listStyle(.sidebar)
            ModelStatusView(controller: modelController)
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
        }
    }

    private var items: [(String, AppModel.Section, String)] {
        switch model.space {
        case .personal:
            return [("Today", .today, "sun.max"), ("Days", .notes, "calendar"),
                    ("Graph", .graph, "point.3.connected.trianglepath.dotted"), ("Search", .search, "magnifyingglass")]
        case .knowledge:
            return [("New note", .newNote, "square.and.pencil"), ("Notes", .notes, "note.text"),
                    ("Graph", .graph, "point.3.connected.trianglepath.dotted"), ("Search", .search, "magnifyingglass")]
        }
    }
}

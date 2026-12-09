import SwiftUI
import DiaryCore

struct SidebarView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var modelController: ModelController

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SpaceSwitcher(space: $model.space)

            VStack(alignment: .leading, spacing: 2) {
                ForEach(items, id: \.section) { item in
                    SidebarRow(
                        title: item.title,
                        icon: item.icon,
                        isSelected: model.section == item.section && item.section != .newNote
                    ) {
                        if item.section == .newNote { model.startNewNote() } else { model.section = item.section }
                    }
                }
            }

            Spacer(minLength: 0)
            ModelStatusView(controller: modelController)
                .font(.caption)
                .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.sidebar)
    }

    private struct Item {
        let title: String
        let section: AppModel.Section
        let icon: String
    }

    private var items: [Item] {
        let graph = Item(title: "Graph", section: .graph, icon: "point.3.connected.trianglepath.dotted")
        let search = Item(title: "Search", section: .search, icon: "magnifyingglass")
        switch model.space {
        case .personal:
            return [Item(title: "Today", section: .today, icon: "sun.max"),
                    Item(title: "Days", section: .notes, icon: "calendar"), graph, search]
        case .knowledge:
            return [Item(title: "New note", section: .newNote, icon: "square.and.pencil"),
                    Item(title: "Notes", section: .notes, icon: "note.text"), graph, search]
        }
    }
}

/// Two-tab pill: the current space sits on a raised white tab.
private struct SpaceSwitcher: View {
    @Binding var space: Space

    var body: some View {
        HStack(spacing: 2) {
            tab("Personal", .personal)
            tab("Knowledge", .knowledge)
        }
        .padding(3)
        .background(Theme.selection.opacity(0.7), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func tab(_ title: String, _ value: Space) -> some View {
        let isOn = space == value
        return Button { space = value } label: {
            Text(title)
                .font(.callout.weight(isOn ? .medium : .regular))
                .foregroundStyle(isOn ? Theme.ink : Theme.muted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background {
                    if isOn {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Theme.surface)
                            .shadow(color: .black.opacity(0.06), radius: 1, y: 1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct SidebarRow: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .frame(width: 18)
                    .foregroundStyle(isSelected ? Theme.accent : Theme.muted)
                Text(title).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
            }
            .font(.body)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Theme.selection : isHovered ? Theme.selection.opacity(0.5) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

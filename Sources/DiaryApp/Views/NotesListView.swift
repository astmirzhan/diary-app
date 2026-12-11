import SwiftUI
import DiaryCore

struct NotesListView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HSplitView {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(model.notes) { note in
                        NoteRow(note: note, isSelected: note.id == model.selectedNoteID) {
                            model.selectedNoteID = note.id
                        }
                    }
                }
                .padding(10)
            }
            .frame(minWidth: 240, idealWidth: 280, maxWidth: 380)
            .background(Theme.background)
            .overlay(alignment: .trailing) { Rectangle().fill(Theme.border).frame(width: 1) }

            Group {
                if let note = model.notes.first(where: { $0.id == model.selectedNoteID }) {
                    NoteEditorView(note: note, showTrackers: note.kind == .day)
                        .padding(.top, 16)
                        .id(note.id)
                } else {
                    Text("Select a note")
                        .font(Theme.serif(17))
                        .foregroundStyle(Theme.muted)
                        .pageBackground()
                }
            }
            .background(Theme.background)
        }
    }
}

/// Date line over a two-line preview; used by the notes list and search results.
struct NoteRow: View {
    let note: Note
    var isSelected = false
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.caption).foregroundStyle(Theme.muted)
                Text(note.body.isEmpty ? "Empty" : note.body)
                    .font(Theme.serif(14))
                    .foregroundStyle(note.body.isEmpty ? Theme.muted : Theme.ink)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Theme.selection : isHovered ? Theme.selection.opacity(0.5) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var title: String {
        if let day = note.day { return DayTitle.short(day) }
        return note.created.formatted(date: .abbreviated, time: .shortened)
    }
}

import SwiftUI
import DiaryCore

struct NotesListView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HSplitView {
            List(selection: $model.selectedNoteID) {
                ForEach(model.notes) { note in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(note.day ?? note.created.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                        Text(note.body.isEmpty ? "Empty" : note.body).lineLimit(2)
                    }
                    .tag(note.id)
                }
            }
            .frame(minWidth: 220, idealWidth: 260, maxWidth: 360)
            Group {
                if let note = model.notes.first(where: { $0.id == model.selectedNoteID }) {
                    NoteEditorView(note: note, showTrackers: note.kind == .day).id(note.id)
                } else {
                    Text("Select a note").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }
}

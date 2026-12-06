import SwiftUI
import DiaryCore

struct SearchView: View {
    @EnvironmentObject var model: AppModel
    @State private var query = ""

    var body: some View {
        VStack {
            TextField("Search", text: $query).textFieldStyle(.roundedBorder).padding([.horizontal, .top], 16)
            List(NoteSearch.search(query, in: model.notes)) { note in
                Button { model.open(note) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(note.day ?? note.created.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                        Text(note.body).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

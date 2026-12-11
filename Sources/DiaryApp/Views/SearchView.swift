import SwiftUI
import DiaryCore

struct SearchView: View {
    @EnvironmentObject var model: AppModel
    @State private var query = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                TextField("Search", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($isFocused)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .card()
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(Theme.accent.opacity(isFocused ? 0.5 : 0), lineWidth: 1)
            )

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(NoteSearch.search(query, in: model.notes)) { note in
                        NoteRow(note: note) { model.open(note) }
                    }
                }
            }
        }
        .frame(maxWidth: Theme.readingWidth)
        .padding(.horizontal, 32)
        .padding(.top, 28)
        .frame(maxWidth: .infinity)
        .background(Theme.background)
        .onAppear { isFocused = true }
    }
}

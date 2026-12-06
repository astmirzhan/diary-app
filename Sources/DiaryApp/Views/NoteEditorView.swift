import SwiftUI
import DiaryCore

/// Plain text editor with autosave one second after typing stops.
struct NoteEditorView: View {
    @EnvironmentObject var model: AppModel
    @State private var draft: Note
    @State private var saveTask: Task<Void, Never>?
    let showTrackers: Bool

    init(note: Note, showTrackers: Bool = false) {
        _draft = State(initialValue: note)
        self.showTrackers = showTrackers
    }

    var body: some View {
        VStack(spacing: 0) {
            if showTrackers { trackerFields.padding([.horizontal, .top], 16) }
            TextEditor(text: $draft.body)
                .font(.body)
                .padding(12)
            SuggestionsBar(
                mentions: model.graph.unresolvedMentions.filter { $0.entryID == draft.id },
                entities: model.graph.entities,
                onResolve: { model.resolve(mentionID: $0, entityID: $1) },
                onDismiss: { model.dismiss(mentionID: $0) }
            )
        }
        .onChange(of: draft) { _ in scheduleSave() }
        .onDisappear { flush() }
    }

    private var trackerFields: some View {
        HStack(spacing: 20) {
            HStack {
                Text("Weight")
                TextField("kg", value: $draft.weight, format: .number.precision(.fractionLength(0...1)))
                    .textFieldStyle(.roundedBorder).frame(width: 70)
                Text("kg").foregroundStyle(.secondary)
            }
            Stepper(value: Binding(get: { draft.mood ?? 5 }, set: { draft.mood = $0 }), in: 1...10) {
                Text("Mood \(draft.mood.map(String.init) ?? "–")")
            }
            Spacer()
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = draft
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            model.noteChanged(snapshot)
        }
    }

    private func flush() {
        guard saveTask != nil else { return }
        saveTask?.cancel()
        saveTask = nil
        model.noteChanged(draft)
    }
}

import SwiftUI
import DiaryCore

/// Plain text editor with autosave one second after typing stops. Text written to the same file
/// elsewhere is never overwritten: a save merges it, and on app activation an editor without
/// unsaved changes shows the stored version.
struct NoteEditorView: View {
    @EnvironmentObject var model: AppModel
    @State private var draft: Note
    @State private var weightText: String
    @State private var saveTask: Task<Void, Never>?
    @State private var tracker: ChangeTracker<Note>
    let showTrackers: Bool

    init(note: Note, showTrackers: Bool = false) {
        _draft = State(initialValue: note)
        _tracker = State(initialValue: ChangeTracker(saved: note))
        _weightText = State(initialValue: WeightInput.format(note.weight))
        self.showTrackers = showTrackers
    }

    var body: some View {
        VStack(spacing: 0) {
            if showTrackers { trackerFields.padding([.horizontal, .top], 16) }
            TextEditor(text: $draft.body)
                .font(.body)
                .padding(12)
            LinksBar(entities: linkedEntities) { model.undoLink(entityID: $0, note: draft) }
            SuggestionsBar(
                mentions: model.graph.unresolvedMentions.filter { $0.entryID == draft.id },
                entities: model.graph.entities,
                onResolve: { model.resolve(mentionID: $0, entityID: $1) },
                onDismiss: { model.dismiss(mentionID: $0) }
            )
        }
        .onChange(of: weightText) { _, text in draft.weight = WeightInput.apply(text, current: draft.weight) }
        .onChange(of: draft) { _, _ in scheduleSave() }
        .onChange(of: model.diskCheck) { _, _ in reloadIfUnchanged() }
        .onDisappear { flush() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in flush() }
    }

    private var linkedEntities: [DiaryEntity] {
        let ids = Set(model.graph.mentions.filter { $0.noteID == draft.id }.map(\.entityID))
        return model.graph.entities.filter { ids.contains($0.id) }
    }

    private var trackerFields: some View {
        HStack(spacing: 20) {
            HStack {
                Text("Weight")
                TextField("kg", text: $weightText)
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
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            saveIfChanged()
        }
    }

    private func flush() {
        saveTask?.cancel()
        saveTask = nil
        saveIfChanged()
    }

    private func saveIfChanged() {
        saveTask = nil
        guard tracker.isChanged(draft) else { return }
        guard let saved = model.save(draft, base: tracker.savedValue) else { return }
        tracker.markSaved(saved)
        if saved != draft { show(saved) }
    }

    /// With unsaved changes nothing happens here: the next save merges instead.
    private func reloadIfUnchanged() {
        guard !tracker.isChanged(draft), let disk = model.diskVersion(of: draft) else { return }
        tracker = ChangeTracker(saved: disk)
        show(disk)
    }

    private func show(_ note: Note) {
        draft = note
        weightText = WeightInput.format(note.weight)
    }
}

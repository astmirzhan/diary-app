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
            VStack(alignment: .leading, spacing: 14) {
                if showTrackers { trackerFields }
                TextEditor(text: $draft.body)
                    .font(Theme.serif(17))
                    .lineSpacing(5)
                    .foregroundStyle(Theme.ink)
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
            }
            .frame(maxWidth: Theme.readingWidth)
            .padding(.horizontal, 32)
            .padding(.top, 12)
            .frame(maxWidth: .infinity)
            VStack(spacing: 0) {
                LinksBar(entities: linkedEntities) { model.undoLink(entityID: $0, note: draft) }
                SuggestionsBar(
                    mentions: model.graph.unresolvedMentions.filter { $0.entryID == draft.id },
                    entities: model.graph.entities,
                    onResolve: { model.resolve(mentionID: $0, entityID: $1) },
                    onDismiss: { model.dismiss(mentionID: $0) }
                )
            }
            .frame(maxWidth: Theme.readingWidth + 40)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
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
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "scalemass").foregroundStyle(Theme.muted)
                TextField("–", text: $weightText)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 44)
                Text("kg").foregroundStyle(Theme.muted)
            }
            .trackerPill()
            HStack(spacing: 6) {
                Image(systemName: "face.smiling").foregroundStyle(Theme.muted)
                Text("Mood")
                Text(draft.mood.map(String.init) ?? "–")
                    .monospacedDigit()
                    .foregroundStyle(Theme.accent)
                Stepper("Mood", value: Binding(get: { draft.mood ?? 5 }, set: { draft.mood = $0 }), in: 1...10)
                    .labelsHidden()
                    .controlSize(.small)
            }
            .trackerPill()
            Spacer()
        }
        .font(.callout)
        .foregroundStyle(Theme.ink)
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

private extension View {
    func trackerPill() -> some View {
        padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
    }
}

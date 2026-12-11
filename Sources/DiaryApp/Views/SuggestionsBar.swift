import SwiftUI
import DiaryCore

/// Non-blocking chips under the editor: pick a candidate, "New", or dismiss.
struct SuggestionsBar: View {
    let mentions: [UnresolvedMention]
    let entities: [DiaryEntity]
    let onResolve: (UUID, UUID?) -> Void
    let onDismiss: (UUID) -> Void

    var body: some View {
        if !mentions.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(mentions) { mention in
                        HStack(spacing: 6) {
                            Text(mention.name).foregroundStyle(Theme.muted)
                            ForEach(mention.candidateEntityIDs, id: \.self) { id in
                                if let entity = entities.first(where: { $0.id == id }) {
                                    choice(entity.name) { onResolve(mention.id, id) }
                                }
                            }
                            choice("New") { onResolve(mention.id, nil) }
                            Button { onDismiss(mention.id) } label: {
                                Image(systemName: "xmark").font(.system(size: 8, weight: .semibold))
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(Theme.muted)
                            .help("Dismiss")
                        }
                        .font(.caption)
                        .padding(.leading, 12).padding(.trailing, 10).padding(.vertical, 5)
                        .background(Theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 8)
            }
        }
    }

    private func choice(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Theme.accent.opacity(0.1), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

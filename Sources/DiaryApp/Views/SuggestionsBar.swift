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
                        HStack(spacing: 4) {
                            Text("\(mention.name):").foregroundStyle(.secondary)
                            ForEach(mention.candidateEntityIDs, id: \.self) { id in
                                if let entity = entities.first(where: { $0.id == id }) {
                                    Button(entity.name) { onResolve(mention.id, id) }
                                }
                            }
                            Button("New") { onResolve(mention.id, nil) }
                            Button { onDismiss(mention.id) } label: { Image(systemName: "xmark") }
                                .help("Dismiss")
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.quaternary, in: Capsule())
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
        }
    }
}

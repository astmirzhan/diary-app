import SwiftUI
import DiaryCore

/// Entities linked to the note, each with a one-tap unlink. Unlinked names are not linked again.
struct LinksBar: View {
    let entities: [DiaryEntity]
    let onUnlink: (UUID) -> Void

    var body: some View {
        if !entities.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(entities) { entity in
                        HStack(spacing: 4) {
                            Text(entity.name)
                            Button { onUnlink(entity.id) } label: { Image(systemName: "xmark") }
                                .buttonStyle(.borderless)
                                .help("Unlink")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.quaternary.opacity(0.5), in: Capsule())
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
            }
        }
    }
}

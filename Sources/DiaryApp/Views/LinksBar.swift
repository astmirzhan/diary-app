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
                        HStack(spacing: 5) {
                            Circle().fill(Theme.accent).frame(width: 5, height: 5)
                            Text(entity.name).foregroundStyle(Theme.ink)
                            Button { onUnlink(entity.id) } label: {
                                Image(systemName: "xmark").font(.system(size: 8, weight: .semibold))
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(Theme.muted)
                            .help("Unlink")
                        }
                        .font(.caption)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 6)
            }
        }
    }
}

import SwiftUI
import DiaryCore

struct EntityCardView: View {
    let entity: DiaryEntity
    let mentions: [(Note, String)]
    let onOpen: (Note) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading) {
                Text(entity.name).font(Theme.serif(24)).foregroundStyle(Theme.ink)
                Text(entity.kind.rawValue.capitalized).font(.caption).foregroundStyle(Theme.accent)
            }
            List(mentions.indices, id: \.self) { i in
                let (note, excerpt) = mentions[i]
                Button { onOpen(note) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(note.day ?? note.created.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption).foregroundStyle(Theme.muted)
                        Text(excerpt).font(Theme.serif(14)).foregroundStyle(Theme.ink).lineLimit(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
            .scrollContentBackground(.hidden)
        }
        .padding(16)
        .background(Theme.background)
    }
}

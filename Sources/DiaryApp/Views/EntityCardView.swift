import SwiftUI
import DiaryCore

struct EntityCardView: View {
    let entity: DiaryEntity
    let mentions: [(Note, String)]
    let onOpen: (Note) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading) {
                Text(entity.name).font(.title2.bold())
                Text(entity.kind.rawValue).font(.caption).foregroundStyle(.secondary)
            }
            List(mentions.indices, id: \.self) { i in
                let (note, excerpt) = mentions[i]
                Button { onOpen(note) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(note.day ?? note.created.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption).foregroundStyle(.secondary)
                        Text(excerpt).lineLimit(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
    }
}

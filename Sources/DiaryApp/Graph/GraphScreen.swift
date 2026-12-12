import SwiftUI
import DiaryCore

/// Graph of the current space; clicking an entity opens its card, clicking a note opens it.
struct GraphScreen: View {
    @EnvironmentObject var model: AppModel
    @State private var selectedEntityID: UUID?

    var body: some View {
        GraphCanvasView(snapshot: snapshot, onOpen: open)
            .background(Theme.background)
            .inspector(isPresented: Binding(
                get: { selectedEntity != nil },
                set: { if !$0 { selectedEntityID = nil } }
            )) {
                if let entity = selectedEntity {
                    EntityCardView(entity: entity, mentions: model.mentions(of: entity)) { model.open($0) }
                        .inspectorColumnWidth(min: 240, ideal: 300, max: 420)
                }
            }
    }

    private var snapshot: GraphSnapshot {
        GraphSnapshot.build(graph: model.graph, notes: model.notes)
    }

    private var selectedEntity: DiaryEntity? {
        model.graph.entities.first { $0.id == selectedEntityID }
    }

    private func open(_ node: GraphNode) {
        switch node.kind {
        case .note:
            if let note = model.notes.first(where: { $0.id == node.id }) { model.open(note) }
        case .entity:
            selectedEntityID = node.id
        }
    }
}

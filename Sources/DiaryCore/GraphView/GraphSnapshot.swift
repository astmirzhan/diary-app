import Foundation

public struct GraphNode: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case note, entity(EntityKind) }
    public let id: UUID
    public let label: String
    public let kind: Kind
    public let degree: Int

    public init(id: UUID, label: String, kind: Kind, degree: Int) {
        self.id = id
        self.label = label
        self.kind = kind
        self.degree = degree
    }
}

public struct GraphEdge: Equatable, Sendable {
    public let from: UUID
    public let to: UUID

    public init(from: UUID, to: UUID) {
        self.from = from
        self.to = to
    }
}

/// Flat nodes + edges view of a space, ready for layout and drawing.
public struct GraphSnapshot: Equatable, Sendable {
    public let nodes: [GraphNode]
    public let edges: [GraphEdge]

    public init(nodes: [GraphNode], edges: [GraphEdge]) {
        self.nodes = nodes
        self.edges = edges
    }

    static let maxLabelLength = 40

    /// Notes first, then entities. Edges are note-to-entity mentions, deduplicated.
    public static func build(graph: DiaryGraph, notes: [Note]) -> GraphSnapshot {
        let noteIDs = Set(notes.map(\.id))
        let entityIDs = Set(graph.entities.map(\.id))

        var seen = Set<[UUID]>()
        var edges: [GraphEdge] = []
        var degree: [UUID: Int] = [:]
        for mention in graph.mentions {
            guard noteIDs.contains(mention.noteID), entityIDs.contains(mention.entityID) else { continue }
            guard seen.insert([mention.noteID, mention.entityID]).inserted else { continue }
            edges.append(GraphEdge(from: mention.noteID, to: mention.entityID))
            degree[mention.noteID, default: 0] += 1
            degree[mention.entityID, default: 0] += 1
        }

        var seenIDs = Set<UUID>()
        let uniqueNotes = notes.filter { seenIDs.insert($0.id).inserted }
        let uniqueEntities = graph.entities.filter { seenIDs.insert($0.id).inserted }
        let noteNodes = uniqueNotes.map {
            GraphNode(id: $0.id, label: label(for: $0), kind: .note, degree: degree[$0.id] ?? 0)
        }
        let entityNodes = uniqueEntities.map {
            GraphNode(id: $0.id, label: $0.name, kind: .entity($0.kind), degree: degree[$0.id] ?? 0)
        }
        return GraphSnapshot(nodes: noteNodes + entityNodes, edges: edges)
    }

    private static func label(for note: Note) -> String {
        if let day = note.day, !day.isEmpty { return day }
        let firstLine = note.body
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? "Untitled"
        return String(firstLine.prefix(maxLabelLength))
    }
}

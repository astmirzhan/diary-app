import Foundation

/// What happens to a name that matches no entity.
public enum LinkPolicy: Sendable {
    /// Create the entity and link it silently (on-device model).
    case createNew
    /// Ask first: the name becomes a suggestion without candidates (no model, stub output).
    case suggestNew
}

/// Turns extraction results into graph mentions. Pure functions over `DiaryGraph`.
public enum Linker {
    public static func apply(
        _ extracted: [ExtractedEntity],
        to note: Note,
        graph: inout DiaryGraph,
        decisions: Decisions,
        policy: LinkPolicy = .createNew
    ) {
        // 1. Forget everything this note said before. Open suggestions keep their ids when
        // asked again, so re-reading an unchanged note leaves the graph unchanged.
        let previousSuggestions = graph.unresolvedMentions.filter { $0.entryID == note.id }
        graph.mentions.removeAll { $0.noteID == note.id }
        graph.unresolvedMentions.removeAll { $0.entryID == note.id }
        graph.relations.removeAll { $0.entryID == note.id }

        for item in extracted {
            let name = item.name.lowercased()
            let surface = item.surface.lowercased()

            // 2. Rejected names are skipped.
            if decisions.rejected.contains(name) || decisions.rejected.contains(surface) { continue }

            // 3. Remembered decision.
            if let id = decisions.aliases[surface] ?? decisions.aliases[name],
               let index = graph.entities.firstIndex(where: { $0.id == id }) {
                link(entityAt: index, item: item, note: note, graph: &graph)
                continue
            }

            // 4. Exact name or alias match, whatever the kind: models confuse kinds
            // ("Ayeka" topic vs project), and a second same-name node is worse than a link.
            let candidates = graph.entities.indices.filter { index in
                let entity = graph.entities[index]
                let known = ([entity.name] + entity.aliases).map { $0.lowercased() }
                return known.contains(name) || known.contains(surface)
            }
            switch (candidates.count, policy) {
            case (0, .createNew):
                graph.entities.append(DiaryEntity(name: item.name, kind: item.kind))
                link(entityAt: graph.entities.count - 1, item: item, note: note, graph: &graph)
            case (1, _):
                link(entityAt: candidates[0], item: item, note: note, graph: &graph)
            default:
                // Several candidates, or a new name under `.suggestNew`: ask the user.
                let alreadyAsked = graph.unresolvedMentions.contains {
                    $0.entryID == note.id && $0.name.lowercased() == name
                }
                if !alreadyAsked {
                    var suggestion = UnresolvedMention(
                        entryID: note.id,
                        name: item.name,
                        candidateEntityIDs: candidates.map { graph.entities[$0].id },
                        kind: item.kind
                    )
                    if let previous = previousSuggestions.first(where: {
                        $0.name == suggestion.name && $0.candidateEntityIDs == suggestion.candidateEntityIDs
                            && $0.kind == suggestion.kind
                    }) {
                        suggestion = previous
                    }
                    graph.unresolvedMentions.append(suggestion)
                }
            }
        }

        removeOrphans(&graph, keeping: decisions)
    }

    /// Removes the link and remembers the name so it is not linked again.
    public static func undoLink(
        entityID: UUID,
        noteID: UUID,
        graph: inout DiaryGraph,
        decisions: inout Decisions
    ) {
        if let entity = graph.entities.first(where: { $0.id == entityID }) {
            // Reject every form that could link this entity again: name, aliases (this covers
            // surfaces learned from notes) and the keys the user resolved to it.
            for form in [entity.name] + entity.aliases { decisions.reject(form) }
            for (key, id) in decisions.aliases where id == entityID { decisions.rejected.insert(key) }
        }
        graph.mentions.removeAll { $0.entityID == entityID && $0.noteID == noteID }
        removeOrphans(&graph, keeping: decisions)
    }

    /// Pass `decisions` so entities that a decision points at are kept.
    public static func removeNote(
        _ noteID: UUID, graph: inout DiaryGraph, decisions: Decisions = Decisions()
    ) {
        graph.mentions.removeAll { $0.noteID == noteID }
        graph.unresolvedMentions.removeAll { $0.entryID == noteID }
        graph.relations.removeAll { $0.entryID == noteID }
        removeOrphans(&graph, keeping: decisions)
    }

    private static func link(
        entityAt index: Int,
        item: ExtractedEntity,
        note: Note,
        graph: inout DiaryGraph
    ) {
        let entity = graph.entities[index]
        let mention = Mention(entityID: entity.id, noteID: note.id, paragraph: item.paragraph)
        if !graph.mentions.contains(mention) { graph.mentions.append(mention) }

        // Learn the surface form so "в Мексике" finds "Мексика" next time.
        let known = ([entity.name] + entity.aliases).map { $0.lowercased() }
        if !known.contains(item.surface.lowercased()) {
            graph.entities[index].aliases.append(item.surface)
        }
    }

    /// Drops entities with no mentions, unless a pending suggestion or a user decision
    /// still points at them (decisions are never rebuilt, so their targets must not vanish).
    private static func removeOrphans(_ graph: inout DiaryGraph, keeping decisions: Decisions) {
        let mentioned = Set(graph.mentions.map(\.entityID))
        let candidates = Set(graph.unresolvedMentions.flatMap(\.candidateEntityIDs))
        let pinned = Set(decisions.aliases.values)
        let removed = Set(
            graph.entities.map(\.id).filter {
                !mentioned.contains($0) && !candidates.contains($0) && !pinned.contains($0)
            }
        )
        guard !removed.isEmpty else { return }
        graph.entities.removeAll { removed.contains($0.id) }
        graph.relations.removeAll {
            removed.contains($0.sourceEntityID) || removed.contains($0.targetEntityID)
        }
    }
}

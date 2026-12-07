import Foundation

public enum EntityKind: String, Codable, Sendable {
    case person
    case project
    case topic
    case emotion
    case place
    case organisation
    case concept
    case resource
    case event
    case subject
}

public struct DiaryEntity: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var kind: EntityKind
    public var aliases: [String]

    public init(
        id: UUID = UUID(),
        name: String,
        kind: EntityKind,
        aliases: [String] = []
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.aliases = aliases
    }
}

public struct DiaryRelation: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let sourceEntityID: UUID
    public let targetEntityID: UUID
    public let entryID: UUID
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        sourceEntityID: UUID,
        targetEntityID: UUID,
        entryID: UUID,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.sourceEntityID = sourceEntityID
        self.targetEntityID = targetEntityID
        self.entryID = entryID
        self.createdAt = createdAt
    }
}

public struct UnresolvedMention: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let entryID: UUID
    public var name: String
    public var candidateEntityIDs: [UUID]
    /// Kind the extractor gave; used when the user picks "New". Older files have none.
    public var kind: EntityKind?

    public init(
        id: UUID = UUID(),
        entryID: UUID,
        name: String,
        candidateEntityIDs: [UUID] = [],
        kind: EntityKind? = nil
    ) {
        self.id = id
        self.entryID = entryID
        self.name = name
        self.candidateEntityIDs = candidateEntityIDs
        self.kind = kind
    }
}

/// A link from a note paragraph to an entity.
public struct Mention: Codable, Equatable, Sendable {
    public let entityID: UUID
    public let noteID: UUID
    public let paragraph: Int

    public init(entityID: UUID, noteID: UUID, paragraph: Int) {
        self.entityID = entityID
        self.noteID = noteID
        self.paragraph = paragraph
    }
}

public struct DiaryGraph: Codable, Equatable, Sendable {
    public var entities: [DiaryEntity]
    public var relations: [DiaryRelation]
    public var unresolvedMentions: [UnresolvedMention]
    public var mentions: [Mention]

    public init(
        entities: [DiaryEntity] = [],
        relations: [DiaryRelation] = [],
        unresolvedMentions: [UnresolvedMention] = [],
        mentions: [Mention] = []
    ) {
        self.entities = entities
        self.relations = relations
        self.unresolvedMentions = unresolvedMentions
        self.mentions = mentions
    }

    private enum CodingKeys: String, CodingKey {
        case entities, relations, unresolvedMentions, mentions
    }

    /// Older graph.json files have no `mentions`; they decode with an empty list.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entities = try container.decodeIfPresent([DiaryEntity].self, forKey: .entities) ?? []
        relations = try container.decodeIfPresent([DiaryRelation].self, forKey: .relations) ?? []
        unresolvedMentions = try container.decodeIfPresent(
            [UnresolvedMention].self, forKey: .unresolvedMentions
        ) ?? []
        mentions = try container.decodeIfPresent([Mention].self, forKey: .mentions) ?? []
    }
}

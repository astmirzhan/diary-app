import Foundation

public enum NoteKind: String, Codable, Sendable {
    case day
    case note
}

/// A Markdown note in one space. Personal day notes carry `day`, `weight` and `mood`.
public struct Note: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let space: Space
    public var kind: NoteKind
    public var created: Date
    /// "YYYY-MM-DD", day notes only.
    public var day: String?
    public var body: String
    /// Kilograms, Personal day notes only.
    public var weight: Double?
    /// 1...10, Personal day notes only.
    public var mood: Int?
    /// Front matter keys the app does not know; kept on save.
    public var extraFrontMatter: [String: String]

    public init(
        id: UUID = UUID(),
        space: Space,
        kind: NoteKind,
        created: Date = Date(),
        day: String? = nil,
        body: String = "",
        weight: Double? = nil,
        mood: Int? = nil,
        extraFrontMatter: [String: String] = [:]
    ) {
        self.id = id
        self.space = space
        self.kind = kind
        self.created = created
        self.day = day
        self.body = body
        self.weight = weight
        self.mood = mood
        self.extraFrontMatter = extraFrontMatter
    }
}

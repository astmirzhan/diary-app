import Foundation

/// User decisions for one space. Keys are lowercased.
public struct Decisions: Codable, Equatable, Sendable {
    /// Lowercased surface form or name -> entity.
    public var aliases: [String: UUID]
    /// Lowercased names that are never auto-linked again in this space.
    public var rejected: Set<String>

    public init(aliases: [String: UUID] = [:], rejected: Set<String> = []) {
        self.aliases = aliases
        self.rejected = rejected
    }

    private enum CodingKeys: String, CodingKey { case aliases, rejected }

    /// Missing keys decode as empty so a partial file does not lose the rest.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        aliases = try container.decodeIfPresent([String: UUID].self, forKey: .aliases) ?? [:]
        rejected = try container.decodeIfPresent(Set<String>.self, forKey: .rejected) ?? []
    }

    public mutating func resolve(_ name: String, to entityID: UUID) {
        let key = name.lowercased()
        aliases[key] = entityID
        rejected.remove(key)
    }

    public mutating func reject(_ name: String) {
        rejected.insert(name.lowercased())
    }
}

/// Reads and writes `decisions.json`. Decisions are user data and are never silently reset.
public final class DecisionStore {
    private let url: URL
    private var loadFailed = false

    public init(url: URL) {
        self.url = url
    }

    /// An absent file gives empty decisions. A file that cannot be decoded is moved to
    /// `decisions.corrupt-<timestamp>.json` before starting empty. A file that cannot be read
    /// makes the next `save` throw instead of overwriting it.
    public func load() -> Decisions {
        loadFailed = false
        guard FileManager.default.fileExists(atPath: url.path) else { return Decisions() }
        guard let data = try? Data(contentsOf: url) else {
            loadFailed = true
            return Decisions()
        }
        if let decisions = try? JSONDecoder().decode(Decisions.self, from: data) { return decisions }
        let stamp = Int(Date().timeIntervalSince1970)
        let aside = url.deletingLastPathComponent()
            .appendingPathComponent("decisions.corrupt-\(stamp)-\(UUID().uuidString.prefix(8)).json")
        do {
            try FileManager.default.moveItem(at: url, to: aside)
        } catch {
            loadFailed = true
        }
        return Decisions()
    }

    public func save(_ decisions: Decisions) throws {
        if loadFailed { throw NoteStorageError.unreadable(url) }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(decisions).write(to: url, options: .atomic)
    }
}

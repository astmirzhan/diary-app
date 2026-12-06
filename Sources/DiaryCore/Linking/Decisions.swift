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

    public init(url: URL) {
        self.url = url
    }

    /// An absent file gives empty decisions. A file that cannot be decoded is moved aside first.
    /// A file that cannot be read gives empty decisions, and `save` then refuses to overwrite it.
    public func load() -> Decisions {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url)
        else { return Decisions() }
        if let decisions = try? JSONDecoder().decode(Decisions.self, from: data) { return decisions }
        try? moveAside()
        return Decisions()
    }

    /// Never overwrites an existing file it cannot decode: it is moved aside first, and an
    /// unreadable file makes this throw.
    public func save(_ decisions: Decisions) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            guard let data = try? Data(contentsOf: url) else { throw NoteStorageError.unreadable(url) }
            if (try? JSONDecoder().decode(Decisions.self, from: data)) == nil { try moveAside() }
        }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(decisions).write(to: url, options: .atomic)
    }

    private func moveAside() throws {
        let stamp = Int(Date().timeIntervalSince1970)
        let aside = url.deletingLastPathComponent()
            .appendingPathComponent("decisions.corrupt-\(stamp)-\(UUID().uuidString.prefix(8)).json")
        try FileManager.default.moveItem(at: url, to: aside)
    }
}

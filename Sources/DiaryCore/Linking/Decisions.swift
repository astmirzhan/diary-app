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

    public mutating func resolve(_ name: String, to entityID: UUID) {
        let key = name.lowercased()
        aliases[key] = entityID
        rejected.remove(key)
    }

    public mutating func reject(_ name: String) {
        rejected.insert(name.lowercased())
    }
}

/// Reads and writes `decisions.json`.
public final class DecisionStore {
    private let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// A missing or unreadable file gives empty decisions.
    public func load() -> Decisions {
        guard let data = try? Data(contentsOf: url),
              let decisions = try? JSONDecoder().decode(Decisions.self, from: data)
        else { return Decisions() }
        return decisions
    }

    public func save(_ decisions: Decisions) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(decisions).write(to: url, options: .atomic)
    }
}

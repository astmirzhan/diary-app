import CryptoKit
import Foundation

/// Caches extraction results per note, keyed by a SHA-256 hash of the body.
public final class ExtractionIndex {
    private struct Entry: Codable {
        var hash: String
        var entities: [ExtractedEntity]
    }

    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// nil when nothing is stored or the body changed since.
    public func cached(for note: Note) -> [ExtractedEntity]? {
        guard let data = try? Data(contentsOf: url(for: note.id)),
              let entry = try? JSONDecoder().decode(Entry.self, from: data),
              entry.hash == Self.hash(note.body)
        else { return nil }
        return entry.entities
    }

    public func store(_ entities: [ExtractedEntity], for note: Note) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(Entry(hash: Self.hash(note.body), entities: entities))
        try data.write(to: url(for: note.id), options: .atomic)
    }

    public func remove(noteID: UUID) throws {
        let target = url(for: noteID)
        if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.removeItem(at: target)
        }
    }

    private func url(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).json")
    }

    static func hash(_ body: String) -> String {
        SHA256.hash(data: Data(body.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

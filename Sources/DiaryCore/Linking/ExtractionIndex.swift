import CryptoKit
import Foundation

/// Caches extraction results per note, keyed by a SHA-256 hash of the body.
public final class ExtractionIndex {
    private struct Entry: Codable {
        var hash: String
        var entities: [ExtractedEntity]
        var extractorVersion: String

        init(hash: String, entities: [ExtractedEntity], extractorVersion: String) {
            self.hash = hash
            self.entities = entities
            self.extractorVersion = extractorVersion
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            hash = try c.decode(String.self, forKey: .hash)
            entities = try c.decode([ExtractedEntity].self, forKey: .entities)
            extractorVersion = try c.decodeIfPresent(String.self, forKey: .extractorVersion) ?? ""
        }
    }

    private let directory: URL
    private let extractorVersion: String

    /// `extractorVersion` identifies the extractor/model; a different version invalidates the cache.
    public init(directory: URL, extractorVersion: String = "") {
        self.directory = directory
        self.extractorVersion = extractorVersion
    }

    /// nil when nothing is stored or the body changed since.
    public func cached(for note: Note) -> [ExtractedEntity]? {
        guard let data = try? Data(contentsOf: url(for: note.id)),
              let entry = try? JSONDecoder().decode(Entry.self, from: data),
              entry.hash == Self.hash(note.body), entry.extractorVersion == extractorVersion
        else { return nil }
        return entry.entities
    }

    public func store(_ entities: [ExtractedEntity], for note: Note) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(Entry(hash: Self.hash(note.body), entities: entities, extractorVersion: extractorVersion))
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

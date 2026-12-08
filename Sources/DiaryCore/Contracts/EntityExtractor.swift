import Foundation

/// An entity found in a note by an extractor.
public struct ExtractedEntity: Equatable, Codable, Sendable {
    /// Canonical form, e.g. "Мексика".
    public var name: String
    /// As written, e.g. "в Мексике".
    public var surface: String
    public var kind: EntityKind
    /// 0-based paragraph index in the note body.
    public var paragraph: Int

    public init(name: String, surface: String, kind: EntityKind, paragraph: Int) {
        self.name = name
        self.surface = surface
        self.kind = kind
        self.paragraph = paragraph
    }
}

public protocol EntityExtractor: Sendable {
    func extract(from text: String, space: Space) async throws -> [ExtractedEntity]
}

/// Placeholder extractor: capitalised words that do not start a sentence.
/// `.person` in Personal, `.concept` in Knowledge.
public struct StubExtractor: EntityExtractor {
    public init() {}

    public func extract(from text: String, space: Space) async throws -> [ExtractedEntity] {
        let kind: EntityKind = space == .personal ? .person : .concept
        var result: [ExtractedEntity] = []
        var seen = Set<String>()

        for (paragraphIndex, paragraph) in Self.paragraphs(of: text).enumerated() {
            var sentenceStart = true
            for token in paragraph.split(whereSeparator: \.isWhitespace) {
                let word = token.trimmingCharacters(in: .punctuationCharacters)
                defer {
                    if let last = token.last, ".!?".contains(last) { sentenceStart = true }
                }
                guard !word.isEmpty else { continue }
                let startsSentence = sentenceStart
                sentenceStart = false
                guard !startsSentence,
                      word.first?.isUppercase == true,
                      seen.insert(word.lowercased()).inserted
                else { continue }
                result.append(ExtractedEntity(
                    name: word,
                    surface: word,
                    kind: kind,
                    paragraph: paragraphIndex
                ))
            }
        }
        return result
    }

    /// Paragraphs are separated by one or more blank lines.
    static func paragraphs(of text: String) -> [String] {
        text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

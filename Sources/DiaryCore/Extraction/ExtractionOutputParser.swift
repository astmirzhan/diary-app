import Foundation

/// Turns raw model output into entities. Accepts the JSON object
/// `{"entities":[{"name","surface","kind","paragraph"}]}`, also when it is wrapped in
/// prose, code fences or preceded by a `<think>` block.
public enum ExtractionOutputParser {
    private struct Output: Decodable {
        let entities: [Item]
    }

    private struct Item: Decodable {
        let name: String
        let surface: String?
        let kind: String
        let paragraph: Int?
    }

    /// Anything unreadable gives `[]`. Use `parseStrict` to tell "no entities" from "unreadable".
    public static func parse(_ text: String) -> [ExtractedEntity] {
        parseStrict(text) ?? []
    }

    /// `[]` for valid output without entities, nil for unreadable or truncated output.
    public static func parseStrict(_ text: String) -> [ExtractedEntity]? {
        let text = withoutThinking(text)
        let items: [Item]
        if let json = balanced(in: text, open: "{", close: "}"),
           let output = try? JSONDecoder().decode(Output.self, from: Data(json.utf8)) {
            items = output.entities
        } else if let json = balanced(in: text, open: "[", close: "]"),
                  let array = try? JSONDecoder().decode([Item].self, from: Data(json.utf8)) {
            // Some models drop the wrapper and return the bare list.
            items = array
        } else {
            return nil
        }

        return items.compactMap { item in
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, let kind = EntityKind(rawValue: item.kind.lowercased()) else { return nil }
            let surface = item.surface?.trimmingCharacters(in: .whitespacesAndNewlines)
            return ExtractedEntity(
                name: name,
                surface: (surface?.isEmpty == false ? surface : nil) ?? name,
                kind: kind,
                paragraph: max(0, item.paragraph ?? 0)
            )
        }
    }

    private static func withoutThinking(_ text: String) -> String {
        guard let end = text.range(of: "</think>", options: .backwards) else { return text }
        return String(text[end.upperBound...])
    }

    /// The first balanced `open...close` span in the text, ignoring brackets inside strings.
    private static func balanced(in text: String, open: Character, close: Character) -> String? {
        guard let start = text.firstIndex(of: open) else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        var index = start
        while index < text.endIndex {
            let char = text[index]
            if inString {
                if escaped { escaped = false }
                else if char == "\\" { escaped = true }
                else if char == "\"" { inString = false }
            } else if char == "\"" {
                inString = true
            } else if char == open {
                depth += 1
            } else if char == close {
                depth -= 1
                if depth == 0 { return String(text[start...index]) }
            }
            index = text.index(after: index)
        }
        return nil
    }
}

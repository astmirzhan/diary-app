import Foundation

/// Markdown with front matter. Unknown keys survive a decode/encode round trip.
public enum NoteMarkdown {
    private static let knownKeys: Set<String> = ["id", "created", "day", "weight", "mood"]

    public static func encode(_ note: Note) -> String {
        var lines = ["---", "id: \(note.id.uuidString)", "created: \(formatter().string(from: note.created))"]
        if let day = note.day { lines.append("day: \(day)") }
        if let weight = note.weight { lines.append("weight: \(weight)") }
        if let mood = note.mood { lines.append("mood: \(mood)") }
        for key in note.extraFrontMatter.keys.sorted() {
            lines.append("\(key): \(note.extraFrontMatter[key] ?? "")")
        }
        lines.append("---")
        return lines.joined(separator: "\n") + "\n\n" + note.body + "\n"
    }

    public static func decode(_ text: String, space: Space, kind: NoteKind) -> Note? {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.first == "---",
              let end = lines.dropFirst().firstIndex(of: "---")
        else { return nil }

        var fields: [String: String] = [:]
        var extras: [String: String] = [:]
        for line in lines[1..<end] {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            if knownKeys.contains(key) { fields[key] = value } else { extras[key] = value }
        }
        guard let idText = fields["id"], let id = UUID(uuidString: idText) else { return nil }

        let body = lines[(end + 1)...].joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Note(
            id: id,
            space: space,
            kind: kind,
            created: fields["created"].flatMap { formatter().date(from: $0) } ?? Date(),
            day: fields["day"],
            body: body,
            weight: fields["weight"].flatMap { Double($0) },
            mood: fields["mood"].flatMap { Int($0) },
            extraFrontMatter: extras
        )
    }

    private static func formatter() -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }
}

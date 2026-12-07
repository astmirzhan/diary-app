import Foundation

/// Markdown with front matter. Unknown keys survive a decode/encode round trip as raw YAML text.
public enum NoteMarkdown {
    private static let knownKeys: Set<String> = ["id", "diary-id", "created", "day", "weight", "mood"]

    /// Result of decoding with the details the repository needs.
    struct Decoded {
        var note: Note
        /// The file carried a valid `id`.
        var idStored: Bool
        var hadFrontMatter: Bool
        /// Every front matter line was understood; if false the file must not be rewritten on load.
        var fullyParsed: Bool
    }

    /// The app id is written as `id:`. If the user's own non-UUID `id:` is kept in
    /// `extraFrontMatter["id"]`, it is emitted verbatim and the app id goes to `diary-id:`.
    /// An unparsable `created` is kept the same way and written back unchanged.
    public static func encode(_ note: Note) -> String {
        let extras = note.extraFrontMatter
        var lines = ["---"]
        lines.append(extras["id"] == nil ? "id: \(note.id.uuidString)" : "diary-id: \(note.id.uuidString)")
        if extras["created"] == nil { lines.append("created: \(formatter().string(from: note.created))") }
        if let day = note.day { lines.append("day: \(day)") }
        if let weight = note.weight { lines.append("weight: \(weight)") }
        if let mood = note.mood { lines.append("mood: \(mood)") }
        for key in extras.keys.sorted() {
            switch key {
            case "diary-id": continue
            case "day" where note.day != nil: continue
            case "weight" where note.weight != nil: continue
            case "mood" where note.mood != nil: continue
            default: break
            }
            let raw = extras[key] ?? ""
            if key.hasPrefix("#raw-") {
                lines.append(raw)
            } else if raw.isEmpty {
                lines.append("\(key):")
            } else if raw.hasPrefix("\n") {
                lines.append("\(key):" + raw)
            } else {
                lines.append("\(key): " + raw)
            }
        }
        lines.append("---")
        return lines.joined(separator: "\n") + "\n\n" + note.body + "\n"
    }

    /// A missing `id` gets a fresh UUID. A file without front matter becomes a note whose body is the whole text.
    public static func decode(_ text: String, space: Space, kind: NoteKind) -> Note? {
        decodeDetailed(text, space: space, kind: kind, fallbackID: UUID(), fallbackCreated: Date()).note
    }

    static func decodeDetailed(
        _ text: String,
        space: Space,
        kind: NoteKind,
        fallbackID: UUID,
        fallbackCreated: Date
    ) -> Decoded {
        var normalized = text
        if normalized.hasPrefix("\u{FEFF}") { normalized.removeFirst() }
        normalized = normalized.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        func isDelimiter(_ line: String) -> Bool {
            line.trimmingCharacters(in: .whitespaces) == "---"
        }

        guard let first = lines.first, isDelimiter(first),
              let end = lines.dropFirst().firstIndex(where: isDelimiter)
        else {
            let body = normalized.trimmingCharacters(in: .newlines)
            return Decoded(
                note: Note(id: fallbackID, space: space, kind: kind, created: fallbackCreated, body: body),
                idStored: false, hadFrontMatter: false, fullyParsed: false
            )
        }

        // Group lines into entries: a top-level `key:` line plus its continuation lines.
        struct Entry { var key: String; var inline: String; var continuation: [String] }
        var entries: [Entry] = []
        var fullyParsed = true
        // Column-0 comments and lines before the first key are kept raw (`#raw-NNNN` extras) and
        // written back before the other keys.
        var rawLines: [String: String] = [:]
        for line in lines[1..<end] {
            if line.hasPrefix("#") {
                rawLines[String(format: "#raw-%04d", rawLines.count)] = line
                continue
            }
            let continues = line.isEmpty || line.first == " " || line.first == "\t"
                || line.hasPrefix("- ") || line == "-"
            if !continues, let colon = line.firstIndex(of: ":") {
                let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                if !key.isEmpty {
                    if entries.contains(where: { $0.key == key }) { fullyParsed = false }
                    let value = String(line[line.index(after: colon)...])
                        .trimmingCharacters(in: .whitespaces)
                    entries.append(Entry(key: key, inline: value, continuation: []))
                    continue
                }
            }
            if entries.isEmpty {
                if !line.isEmpty {
                    rawLines[String(format: "#raw-%04d", rawLines.count)] = line
                    fullyParsed = false
                }
            } else {
                entries[entries.count - 1].continuation.append(line)
            }
        }

        var fields: [String: String] = [:]
        var extras: [String: String] = [:]
        var rawByKey: [String: String] = [:]
        extras.merge(rawLines) { $1 }
        for var entry in entries {
            while entry.continuation.last?.isEmpty == true { entry.continuation.removeLast() }
            let raw = ([entry.inline] + entry.continuation).joined(separator: "\n")
            rawByKey[entry.key] = raw
            if knownKeys.contains(entry.key), entry.continuation.isEmpty {
                fields[entry.key] = unquote(entry.inline)
            } else {
                extras[entry.key] = raw
            }
        }

        // `diary-id` wins; the user's own `id` is then kept verbatim. Otherwise a UUID `id` is
        // the app id, and anything else stays as the user's text.
        let diaryID = fields["diary-id"].flatMap { UUID(uuidString: $0) }
        let plainID = fields["id"].flatMap { UUID(uuidString: $0) }
        let storedID = diaryID ?? plainID
        if let raw = rawByKey["id"], diaryID != nil || plainID == nil { extras["id"] = raw }
        let created = fields["created"].flatMap { formatter().date(from: $0) }
        let weight = fields["weight"].flatMap { Double($0) }
        let mood = fields["mood"].flatMap { Int($0) }
        // Known keys we cannot read stay as raw text instead of vanishing.
        if let raw = fields["created"], created == nil { extras["created"] = raw }
        if let raw = fields["weight"], weight == nil { extras["weight"] = raw }
        if let raw = fields["mood"], mood == nil { extras["mood"] = raw }

        let body = lines[(end + 1)...].joined(separator: "\n").trimmingCharacters(in: .newlines)
        let note = Note(
            id: storedID ?? fallbackID,
            space: space,
            kind: kind,
            created: created ?? fallbackCreated,
            day: fields["day"],
            body: body,
            weight: weight,
            mood: mood,
            extraFrontMatter: extras
        )
        return Decoded(note: note, idStored: storedID != nil, hadFrontMatter: true, fullyParsed: fullyParsed)
    }

    private static func unquote(_ value: String) -> String {
        guard value.count >= 2, let first = value.first, first == value.last,
              first == "\"" || first == "'"
        else { return value }
        return String(value.dropFirst().dropLast())
    }

    private static func formatter() -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }
}

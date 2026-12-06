import Foundation

public enum NoteSearch {
    /// Case- and diacritic-insensitive substring search over note bodies, newest first.
    /// The caller passes notes of the current space only.
    public static func search(_ query: String, in notes: [Note]) -> [Note] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return notes
            .filter { $0.body.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            .sorted { $0.created > $1.created }
    }
}

import Foundation

public enum NoteSearch {
    private static let endings = Set("аеёиоуыэюяйьъ")

    private static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Words of 5+ letters lose one trailing vowel or soft/hard sign, so that
    /// "мексика" matches "Мексике". Shorter words match as written.
    private static func stem(_ word: String) -> String {
        guard word.count >= 5, let last = word.last, endings.contains(last) else { return word }
        return String(word.dropLast())
    }

    /// Case- and diacritic-insensitive search over note bodies, newest first.
    /// Every query word must match as a substring (AND); the caller passes notes of one space.
    public static func search(_ query: String, in notes: [Note]) -> [Note] {
        let words = fold(query).split(whereSeparator: \.isWhitespace).map { stem(String($0)) }
        guard !words.isEmpty else { return [] }
        return notes
            .filter { note in
                let body = fold(note.body)
                return words.allSatisfy { body.contains($0) }
            }
            .sorted { $0.created > $1.created }
    }
}

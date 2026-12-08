import Foundation

public enum NoteList {
    /// A list read in the background, with notes saved after the read started (`newer`) taking
    /// precedence over their loaded versions. Newest first, like `NoteRepository.all`.
    public static func merge(loaded: [Note], newer: [Note]) -> [Note] {
        guard !newer.isEmpty else { return loaded }
        var byID = Dictionary(loaded.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for note in newer { byID[note.id] = note }
        return byID.values.sorted { $0.created > $1.created }
    }
}

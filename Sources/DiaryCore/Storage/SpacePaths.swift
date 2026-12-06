import Foundation

/// Folder layout of the storage root. Each space has its own subtree.
public struct SpacePaths: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    /// iCloud Documents/DiaryApp when available, else Application Support/DiaryApp.
    public static func defaultRoot() -> URL {
        if let iCloud = FileManager.default.url(forUbiquityContainerIdentifier: nil) {
            return iCloud
                .appendingPathComponent("Documents", isDirectory: true)
                .appendingPathComponent("DiaryApp", isDirectory: true)
        }
        let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        )[0]
        return support.appendingPathComponent("DiaryApp", isDirectory: true)
    }

    public func directory(for space: Space) -> URL {
        root.appendingPathComponent(space.folderName, isDirectory: true)
    }

    public func notesDirectory(for space: Space) -> URL {
        directory(for: space).appendingPathComponent(
            space == .personal ? "days" : "notes", isDirectory: true
        )
    }

    public func indexDirectory(for space: Space) -> URL {
        directory(for: space).appendingPathComponent(".index", isDirectory: true)
    }

    public func decisionsURL(for space: Space) -> URL {
        directory(for: space).appendingPathComponent("decisions.json")
    }

    public func graphURL(for space: Space) -> URL {
        indexDirectory(for: space).appendingPathComponent("graph.json")
    }
}

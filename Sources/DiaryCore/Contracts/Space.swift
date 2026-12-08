import Foundation

/// The two fully separate spaces of the app. Nothing is shared between them.
public enum Space: String, CaseIterable, Codable, Sendable {
    case personal
    case knowledge
}

extension Space {
    /// Folder name under the storage root.
    public var folderName: String {
        switch self {
        case .personal: return "Personal"
        case .knowledge: return "Knowledge"
        }
    }
}

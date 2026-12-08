import Foundation

/// MLX needs its compiled Metal shaders (`default.metallib` in the mlx-swift `Cmlx` resource
/// bundle). Xcode builds include them; plain `swift build` / `swift run` builds do not, and the
/// first model call would fail there.
public enum MetalLibrary {
    public static var isAvailable: Bool {
        candidates().contains { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func candidates() -> [URL] {
        var folders: [URL] = []
        if let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() {
            folders.append(executable.deletingLastPathComponent())
        }
        if let resources = Bundle.main.resourceURL { folders.append(resources) }
        folders.append(Bundle.main.bundleURL)
        let bundle = "mlx-swift_Cmlx.bundle"
        return folders.flatMap { folder in [
            folder.appendingPathComponent("\(bundle)/default.metallib"),
            folder.appendingPathComponent("\(bundle)/Contents/Resources/default.metallib"),
            folder.appendingPathComponent("default.metallib"),
            folder.appendingPathComponent("mlx.metallib")
        ] }
    }
}

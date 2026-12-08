import Foundation

/// A model downloaded into a Hugging Face style cache:
/// `<root>/models--<org>--<name>/refs/main` names the commit, `snapshots/<commit>/` holds the files.
public enum ModelSnapshot {
    /// The snapshot folder of `modelID`, or nil when nothing was downloaded.
    public static func directory(cacheRoot: URL, modelID: String) -> URL? {
        let model = cacheRoot.appendingPathComponent(
            "models--" + modelID.replacingOccurrences(of: "/", with: "--"), isDirectory: true
        )
        let snapshots = model.appendingPathComponent("snapshots", isDirectory: true)
        let fileManager = FileManager.default
        if let commit = try? String(contentsOf: model.appendingPathComponent("refs/main"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines), !commit.isEmpty {
            let pinned = snapshots.appendingPathComponent(commit, isDirectory: true)
            if fileManager.fileExists(atPath: pinned.path) { return pinned }
        }
        let folders = (try? fileManager.contentsOfDirectory(at: snapshots, includingPropertiesForKeys: nil)) ?? []
        return folders.count == 1 ? folders[0] : nil
    }

    /// True when every weight file the index names (or the single `model.safetensors`),
    /// `tokenizer.json` and `config.json` are present.
    public static func isComplete(_ directory: URL) -> Bool {
        let fileManager = FileManager.default
        func has(_ name: String) -> Bool {
            fileManager.fileExists(atPath: directory.appendingPathComponent(name).path)
        }
        guard has("config.json"), has("tokenizer.json") else { return false }
        let indexURL = directory.appendingPathComponent("model.safetensors.index.json")
        if let data = try? Data(contentsOf: indexURL) {
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let map = object["weight_map"] as? [String: String], !map.isEmpty
            else { return false }
            return Set(map.values).allSatisfy(has)
        }
        return has("model.safetensors")
    }

    /// The snapshot folder when it is complete, else nil.
    public static func completeDirectory(cacheRoot: URL, modelID: String) -> URL? {
        guard let directory = directory(cacheRoot: cacheRoot, modelID: modelID), isComplete(directory)
        else { return nil }
        return directory
    }
}

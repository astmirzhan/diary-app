import Foundation
import DiaryCore
import HuggingFace
import MLXHuggingFace
import MLXLMCommon

/// Downloads model weights into Application Support (never iCloud) and reports progress.
public struct ModelDownloader: Sendable {
    public let modelID: String
    public let directory: URL

    public init(modelID: String = MLXExtractor.defaultModelID, directory: URL = ModelDownloader.defaultDirectory()) {
        self.modelID = modelID
        self.directory = directory
    }

    /// `~/Library/Application Support/DiaryApp-Models`, outside the iCloud-synced notes.
    /// `DIARY_MODEL_DIR` overrides it (development).
    public static func defaultDirectory() -> URL {
        if let override = ProcessInfo.processInfo.environment["DIARY_MODEL_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DiaryApp-Models", isDirectory: true)
    }

    /// True when weights for `modelID` are already on disk.
    public var isDownloaded: Bool {
        let folder = "models--" + modelID.replacingOccurrences(of: "/", with: "--")
        let root = directory.appendingPathComponent(folder, isDirectory: true)
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
            return false
        }
        return files.contains { ($0 as? URL)?.pathExtension == "safetensors" }
    }

    /// Downloads the weights, tokenizer and config. `progress` gets 0...1.
    public func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let hub = HubClient(cache: HubCache(cacheDirectory: directory))
        let downloader = #hubDownloader(hub)
        _ = try await downloader.download(
            id: modelID,
            revision: nil,
            matching: ["*.safetensors", "*.json", "*.jinja", "tokenizer.model"],
            useLatest: false,
            progressHandler: { progress($0.fractionCompleted) }
        )
    }
}

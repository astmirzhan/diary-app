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

    /// True when the snapshot is complete: every weight file, `tokenizer.json` and `config.json`.
    /// An interrupted download is not "downloaded".
    public var isDownloaded: Bool { snapshotDirectory != nil }

    /// The complete local snapshot the model is loaded from, without any network access.
    public var snapshotDirectory: URL? {
        ModelSnapshot.completeDirectory(cacheRoot: directory, modelID: modelID)
    }

    /// Downloads the weights, tokenizer and config. `progress` gets 0...1.
    /// Throws when the snapshot is still incomplete afterwards.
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
        guard isDownloaded else { throw ModelError.incomplete }
    }
}

public enum ModelError: Error, Equatable {
    /// Some weight, tokenizer or config file is missing from the local snapshot.
    case incomplete
}

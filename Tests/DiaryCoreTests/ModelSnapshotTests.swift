import XCTest
@testable import DiaryCore

final class ModelSnapshotTests: XCTestCase {
    private var root: URL!
    private let modelID = "mlx-community/gemma-2-9b-it-4bit"

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("snapshot-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeSnapshot(commit: String = "abc123", files: [String: String]) throws -> URL {
        let model = root.appendingPathComponent("models--mlx-community--gemma-2-9b-it-4bit")
        let snapshot = model.appendingPathComponent("snapshots/\(commit)")
        try FileManager.default.createDirectory(at: snapshot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: model.appendingPathComponent("refs"), withIntermediateDirectories: true)
        try "\(commit)\n".write(to: model.appendingPathComponent("refs/main"), atomically: true, encoding: .utf8)
        for (name, content) in files {
            try content.write(to: snapshot.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        return snapshot
    }

    private let index = #"{"metadata":{},"weight_map":{"a.weight":"model-00001-of-00002.safetensors","b.weight":"model-00002-of-00002.safetensors"}}"#

    func testCompleteShardedSnapshot() throws {
        let snapshot = try makeSnapshot(files: [
            "config.json": "{}", "tokenizer.json": "{}", "model.safetensors.index.json": index,
            "model-00001-of-00002.safetensors": "x", "model-00002-of-00002.safetensors": "x"
        ])
        XCTAssertEqual(ModelSnapshot.directory(cacheRoot: root, modelID: modelID)?.standardizedFileURL,
                       snapshot.standardizedFileURL)
        XCTAssertTrue(ModelSnapshot.isComplete(snapshot))
        XCTAssertNotNil(ModelSnapshot.completeDirectory(cacheRoot: root, modelID: modelID))
    }

    func testInterruptedDownloadIsIncomplete() throws {
        let snapshot = try makeSnapshot(files: [
            "config.json": "{}", "tokenizer.json": "{}", "model.safetensors.index.json": index,
            "model-00001-of-00002.safetensors": "x"
        ])
        XCTAssertFalse(ModelSnapshot.isComplete(snapshot))
        XCTAssertNil(ModelSnapshot.completeDirectory(cacheRoot: root, modelID: modelID))
    }

    func testSingleFileSnapshotNeedsTokenizerAndConfig() throws {
        var snapshot = try makeSnapshot(files: ["config.json": "{}", "model.safetensors": "x"])
        XCTAssertFalse(ModelSnapshot.isComplete(snapshot))
        try "{}".write(to: snapshot.appendingPathComponent("tokenizer.json"), atomically: true, encoding: .utf8)
        XCTAssertTrue(ModelSnapshot.isComplete(snapshot))
        snapshot = try makeSnapshot(commit: "def", files: ["config.json": "{}", "tokenizer.json": "{}"])
        XCTAssertFalse(ModelSnapshot.isComplete(snapshot))
    }

    func testNothingDownloaded() {
        XCTAssertNil(ModelSnapshot.directory(cacheRoot: root, modelID: modelID))
        XCTAssertNil(ModelSnapshot.completeDirectory(cacheRoot: root, modelID: modelID))
    }
}

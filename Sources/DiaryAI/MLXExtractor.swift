import Foundation
import DiaryCore
import HuggingFace
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

/// Entity extraction with an on-device MLX model.
/// The model loads on first use and unloads after `idleTimeout` without requests.
public struct MLXExtractor: EntityExtractor {
    /// Winner of the on-device benchmark (docs/spike/2026-12-model-bench-report.md).
    public static let defaultModelID = "mlx-community/gemma-2-9b-it-4bit"
    /// Bump when the model or prompts change so cached extractions are redone.
    public static let version = "gemma-2-9b-it-4bit/1"

    private let engine: MLXEngine
    private let personalPrompt: String
    private let knowledgePrompt: String

    /// - Parameters:
    ///   - modelDirectory: where weights are stored (Application Support, never iCloud).
    ///   - modelID: Hugging Face id of an MLX conversion.
    public init(
        modelDirectory: URL,
        modelID: String = MLXExtractor.defaultModelID,
        personalPrompt: String = MLXExtractor.prompt(for: .personal),
        knowledgePrompt: String = MLXExtractor.prompt(for: .knowledge),
        idleTimeout: Duration = .seconds(300),
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) {
        self.engine = MLXEngine(
            modelID: modelID,
            cacheDirectory: modelDirectory,
            idleTimeout: idleTimeout,
            onProgress: onProgress
        )
        self.personalPrompt = personalPrompt
        self.knowledgePrompt = knowledgePrompt
    }

    public func extract(from text: String, space: DiaryCore.Space) async throws -> [ExtractedEntity] {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let prompt = space == .personal ? personalPrompt : knowledgePrompt
        let output = try await engine.respond(instructions: prompt, text: text)
        return Self.parse(output)
    }

    /// Model output → entities; invalid JSON gives `[]`, unknown kinds are dropped.
    public static func parse(_ json: String) -> [ExtractedEntity] {
        ExtractionOutputParser.parse(json)
    }

    /// Prompt shipped with the app for a space.
    public static func prompt(for space: DiaryCore.Space) -> String {
        let name = space == .personal ? "prompt_personal" : "prompt_knowledge"
        guard let url = Bundle.module.url(forResource: name, withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return "" }
        return text
    }
}

/// Owns the loaded model and unloads it when idle.
actor MLXEngine {
    private let modelID: String
    private let cacheDirectory: URL
    private let idleTimeout: Duration
    private let onProgress: (@Sendable (Double) -> Void)?

    private var container: ModelContainer?
    private var loading: Task<ModelContainer, Error>?
    private var unloadTask: Task<Void, Never>?

    init(
        modelID: String,
        cacheDirectory: URL,
        idleTimeout: Duration,
        onProgress: (@Sendable (Double) -> Void)?
    ) {
        self.modelID = modelID
        self.cacheDirectory = cacheDirectory
        self.idleTimeout = idleTimeout
        self.onProgress = onProgress
    }

    func respond(instructions: String, text: String) async throws -> String {
        unloadTask?.cancel()
        defer { scheduleUnload() }
        let model = try await loadedContainer()
        let parameters = GenerateParameters(maxTokens: 700, temperature: 0)
        let context: [String: any Sendable] = ["enable_thinking": false]
        do {
            let session = ChatSession(
                model, instructions: instructions,
                generateParameters: parameters, additionalContext: context
            )
            return try await session.respond(to: text)
        } catch {
            // Some chat templates (Gemma) have no system role: fold the prompt into the user turn.
            let session = ChatSession(model, generateParameters: parameters, additionalContext: context)
            return try await session.respond(to: instructions + "\n\nNote:\n" + text)
        }
    }

    private func loadedContainer() async throws -> ModelContainer {
        if let container { return container }
        if let loading { return try await loading.value }
        let task = Task { [modelID, cacheDirectory, onProgress] in
            try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            let hub = HubClient(cache: HubCache(cacheDirectory: cacheDirectory))
            return try await LLMModelFactory.shared.loadContainer(
                from: #hubDownloader(hub),
                using: #huggingFaceTokenizerLoader(),
                configuration: ModelConfiguration(id: modelID),
                progressHandler: { progress in onProgress?(progress.fractionCompleted) }
            )
        }
        loading = task
        defer { loading = nil }
        let loaded = try await task.value
        container = loaded
        return loaded
    }

    private func scheduleUnload() {
        unloadTask?.cancel()
        let timeout = idleTimeout
        unloadTask = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            await self?.unload()
        }
    }

    private func unload() {
        container = nil
    }
}

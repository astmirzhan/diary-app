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
    /// Cache version of the default model: model name plus a hash of both shipped prompts,
    /// so a model or prompt change re-extracts every note.
    public static let version = MLXExtractor.version(modelID: defaultModelID)

    /// Cache version for `modelID` with the shipped prompts.
    public static func version(modelID: String) -> String {
        MLXExtractor.modelVersion(modelID: modelID, prompts: [prompt(for: .personal), prompt(for: .knowledge)])
    }

    private static func modelVersion(modelID: String, prompts: [String]) -> String {
        let model = modelID.split(separator: "/").last.map(String.init) ?? modelID
        return ExtractionPrompt.version(model: model, prompts: prompts)
    }

    private let engine: MLXEngine
    private let personalPrompt: String
    /// Cache version of this instance (its model and prompts).
    public let version: String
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
        self.version = Self.modelVersion(modelID: modelID, prompts: [personalPrompt, knowledgePrompt])
        self.knowledgePrompt = knowledgePrompt
    }

    public func extract(from text: String, space: DiaryCore.Space) async throws -> [ExtractedEntity] {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let prompt = space == .personal ? personalPrompt : knowledgePrompt
        let output = try await engine.respond(to: ExtractionPrompt.userTurn(prompt: prompt, note: text))
        // Truncated or prose output must not be cached as "no entities".
        guard let entities = ExtractionOutputParser.parseStrict(output) else {
            throw ExtractionError.unreadableOutput
        }
        return entities
    }

    /// Model output → entities; invalid JSON gives `[]`, unknown kinds are dropped.
    public static func parse(_ json: String) -> [ExtractedEntity] {
        ExtractionOutputParser.parse(json)
    }

    /// Prompt shipped with the app for a space. A missing prompt is a broken build: without it
    /// the model gets no instructions and every note silently loses its links.
    public static func prompt(for space: DiaryCore.Space) -> String {
        let name = space == .personal ? "prompt_personal" : "prompt_knowledge"
        guard let url = Bundle.module.url(forResource: name, withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { fatalError("Missing extraction prompt resource \(name).md") }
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

    /// One user turn, no system message: Gemma's template drops system messages silently.
    /// No retry: a failure (including cancellation) is reported to the caller.
    func respond(to userTurn: String) async throws -> String {
        unloadTask?.cancel()
        defer { scheduleUnload() }
        let model = try await loadedContainer()
        let parameters = GenerateParameters(maxTokens: 1500, temperature: 0)
        let context: [String: any Sendable] = ["enable_thinking": false]
        let session = ChatSession(model, generateParameters: parameters, additionalContext: context)
        return try await session.respond(to: userTurn)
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

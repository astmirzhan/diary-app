import SwiftUI
import DiaryAI
import DiaryCore

/// On-device model state: download on request, then switch extraction from the stub to the model.
/// A model that fails to load or run is reported as `.failed`; extraction meanwhile falls back
/// to exact matches and suggestions.
@MainActor
final class ModelController: ObservableObject {
    enum State: Equatable {
        case notDownloaded
        case downloading(Double)
        case ready
        case failed(String)
        /// This build has no compiled Metal shaders (`swift run`); the model cannot run.
        case unavailable
    }

    @Published private(set) var state: State
    private let downloader: ModelDownloader
    private let coordinator: ExtractionCoordinator
    private let resync: () -> Void

    init(downloader: ModelDownloader, coordinator: ExtractionCoordinator, resync: @escaping () -> Void) {
        self.downloader = downloader
        self.coordinator = coordinator
        self.resync = resync
        if !MetalLibrary.isAvailable {
            state = .unavailable
        } else {
            state = downloader.isDownloaded ? .ready : .notDownloaded
        }
        observeFailures()
    }

    private func observeFailures() {
        let coordinator = coordinator
        Task { [weak self] in
            await coordinator.setOnExtractorFailed { [weak self] in
                Task { @MainActor in self?.modelFailed() }
            }
        }
    }

    /// The extractor to start with: the model when its weights are complete on disk and this
    /// build can run it, else the stub. Stub output is only suggested, never linked as new entities.
    static func initialExtractor(_ downloader: ModelDownloader) -> (EntityExtractor, String, LinkPolicy) {
        guard MetalLibrary.isAvailable, downloader.isDownloaded else { return (StubExtractor(), "stub-1", .suggestNew) }
        let model = MLXExtractor(modelDirectory: downloader.directory, modelID: downloader.modelID)
        return (model, model.version, .createNew)
    }

    func download() {
        switch state {
        case .notDownloaded, .failed: break
        default: return
        }
        if downloader.isDownloaded {
            useModel()
            return
        }
        state = .downloading(0)
        Task {
            do {
                try await downloader.download { fraction in
                    Task { @MainActor [weak self] in
                        if case .downloading = self?.state { self?.state = .downloading(fraction) }
                    }
                }
                useModel()
            } catch {
                state = .failed("Download failed")
            }
        }
    }

    /// Switches extraction to a fresh model instance and re-reads every note.
    private func useModel() {
        let model = MLXExtractor(modelDirectory: downloader.directory, modelID: downloader.modelID)
        state = .ready
        Task {
            await coordinator.setExtractor(model, version: model.version, policy: .createNew)
            resync()
        }
    }

    private func modelFailed() {
        guard state == .ready else { return }
        state = .failed("AI model failed")
    }
}

/// Sidebar footer: download button, progress or a short error.
struct ModelStatusView: View {
    @ObservedObject var controller: ModelController

    var body: some View {
        switch controller.state {
        case .ready:
            EmptyView()
        case .notDownloaded:
            Button("Download AI model · 5 GB") { controller.download() }
                .buttonStyle(.link)
        case .downloading(let fraction):
            ProgressView(value: fraction) { Text("AI model").font(.caption) }
        case .failed(let message):
            Button("\(message). Retry") { controller.download() }
                .buttonStyle(.link)
        case .unavailable:
            Text("AI model needs the Xcode build").font(.caption).foregroundStyle(.secondary)
        }
    }
}

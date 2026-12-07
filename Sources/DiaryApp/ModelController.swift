import SwiftUI
import DiaryAI
import DiaryCore

/// On-device model state: download on request, then switch extraction from the stub to the model.
@MainActor
final class ModelController: ObservableObject {
    enum State: Equatable {
        case notDownloaded
        case downloading(Double)
        case ready
        case failed
    }

    @Published private(set) var state: State
    private let downloader: ModelDownloader
    private let coordinator: ExtractionCoordinator
    private let resync: () -> Void

    init(downloader: ModelDownloader, coordinator: ExtractionCoordinator, resync: @escaping () -> Void) {
        self.downloader = downloader
        self.coordinator = coordinator
        self.resync = resync
        state = downloader.isDownloaded ? .ready : .notDownloaded
    }

    /// The extractor to start with: the model when its weights are on disk, else the stub.
    /// Stub output is only suggested, never linked as new entities.
    static func initialExtractor(_ downloader: ModelDownloader) -> (EntityExtractor, String, LinkPolicy) {
        guard downloader.isDownloaded else { return (StubExtractor(), "stub-1", .suggestNew) }
        let model = MLXExtractor(modelDirectory: downloader.directory, modelID: downloader.modelID)
        return (model, model.version, .createNew)
    }

    func download() {
        guard state == .notDownloaded || state == .failed else { return }
        state = .downloading(0)
        Task {
            do {
                try await downloader.download { fraction in
                    Task { @MainActor [weak self] in
                        if case .downloading = self?.state { self?.state = .downloading(fraction) }
                    }
                }
                let model = MLXExtractor(modelDirectory: downloader.directory, modelID: downloader.modelID)
                await coordinator.setExtractor(model, version: model.version, policy: .createNew)
                state = .ready
                resync()
            } catch {
                state = .failed
            }
        }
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
        case .failed:
            Button("Download failed. Retry") { controller.download() }
                .buttonStyle(.link)
        }
    }
}

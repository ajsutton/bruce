import Foundation
import ImageIO
import OSLog

/// Shares authorized images and in-flight requests across the picker and call surfaces.
@MainActor
final class BruceGatewayAvatarStore {
  private struct Load: Sendable {
    let id: UUID
    let task: Task<Void, Never>
    var readers: [UUID: CheckedContinuation<Void, Never>] = [:]

    func cancel() {
      task.cancel()
      resumeReaders()
    }

    func resumeReaders() {
      for reader in readers.values { reader.resume() }
    }
  }

  private typealias Source = OpenClawAgent.Avatar
  private var sources: Set<Source> = []
  private var images: [Source: CGImage] = [:]
  private var loads: [Source: Load] = [:]
  private let logger = Logger(subsystem: "net.symphonious.bruce", category: "VoiceAvatar")

  deinit {
    for load in loads.values { load.cancel() }
  }

  func updateSources(in agents: [OpenClawAgent]) {
    sources = Set(
      agents.compactMap { agent in
        guard agent.gatewayAvatarURL != nil else { return nil }
        return agent.avatar
      })
    images = images.filter { sources.contains($0.key) }
    for source in Array(loads.keys) where !sources.contains(source) {
      loads.removeValue(forKey: source)?.cancel()
    }
  }

  func cachedImage(for source: OpenClawAgent.Avatar) -> CGImage? {
    images[source]
  }

  func image(
    for source: OpenClawAgent.Avatar, load: @escaping @MainActor () async throws -> CGImage?
  ) async -> CGImage? {
    guard !Task.isCancelled, sources.contains(source) else { return nil }
    if let image = cachedImage(for: source) { return image }
    let readerID = UUID()
    await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        guard !Task.isCancelled else {
          continuation.resume()
          return
        }
        if loads[source] == nil { startLoad(for: source, load: load) }
        loads[source]?.readers[readerID] = continuation
      }
    } onCancel: {
      Task { @MainActor [weak self] in
        self?.loads[source]?.readers.removeValue(forKey: readerID)?.resume()
      }
    }
    return Task.isCancelled ? nil : cachedImage(for: source)
  }

  private func startLoad(for source: Source, load: @escaping @MainActor () async throws -> CGImage?)
  {
    let id = UUID()
    let task = Task { [weak self] in
      var image: CGImage?
      do {
        try Task.checkCancellation()
        image = try await load()
      } catch {
        if !Task.isCancelled {
          self?.logger.debug("Gateway avatar unavailable: \(error, privacy: .private)")
        }
      }
      self?.finishLoad(for: source, id: id, image: Task.isCancelled ? nil : image)
    }
    loads[source] = Load(id: id, task: task)
  }

  private func finishLoad(for source: Source, id: UUID, image: CGImage?) {
    guard loads[source]?.id == id, let load = loads.removeValue(forKey: source) else { return }
    if let image {
      if images.count == 16, let candidate = images.keys.first {
        images.removeValue(forKey: candidate)
      }
      images[source] = image
    }
    load.resumeReaders()
  }
}

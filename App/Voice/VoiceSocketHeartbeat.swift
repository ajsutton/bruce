import Foundation

/// The next heartbeat interval is also the deadline for the previous pong.
@MainActor
final class VoiceSocketHeartbeat {
  typealias Pong = @MainActor @Sendable (Bool) -> Void
  typealias Ping = @MainActor (@escaping Pong) -> Void

  private let wait: @MainActor () async throws -> Void
  private var task: Task<Void, Never>?
  private var pending: UUID?

  init(
    wait: @escaping @MainActor () async throws -> Void = {
      try await Task.sleep(for: .seconds(15))
    }
  ) {
    self.wait = wait
  }

  deinit { task?.cancel() }

  func start(for socket: URLSessionWebSocketTask, onDisconnect: @escaping @MainActor () -> Void) {
    start(
      sendPing: { pong in
        socket.sendPing { error in
          Task { @MainActor in pong(error == nil) }
        }
      },
      onDisconnect: onDisconnect)
  }

  func start(sendPing: @escaping Ping, onDisconnect: @escaping @MainActor () -> Void) {
    stop()
    task = Task { [weak self, wait] in
      do {
        while !Task.isCancelled {
          try await wait()
          try Task.checkCancellation()
          guard let self else { return }
          guard self.pending == nil else {
            self.stop()
            onDisconnect()
            return
          }
          let ping = UUID()
          self.pending = ping
          sendPing { [weak self] succeeded in
            self?.receivedPong(ping, succeeded: succeeded, onDisconnect: onDisconnect)
          }
        }
      } catch {}
    }
  }

  func stop() {
    task?.cancel()
    task = nil
    pending = nil
  }

  private func receivedPong(
    _ ping: UUID, succeeded: Bool, onDisconnect: @MainActor () -> Void
  ) {
    guard pending == ping else { return }
    pending = nil
    if !succeeded {
      stop()
      onDisconnect()
    }
  }
}

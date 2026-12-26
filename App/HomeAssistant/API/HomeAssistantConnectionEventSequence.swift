import Foundation

enum HomeAssistantConnectionEvent: Sendable, Equatable {
  case message(Data)
  case subscriptionsReady
}

struct HomeAssistantConnectionPublication: Sendable {
  let buffered: [Data]
  let subscriptionsReady: Bool
  let stream: HomeAssistantConnectionEventSequence
}

struct HomeAssistantConnectionEventSequence: AsyncSequence, Sendable {
  typealias Element = HomeAssistantConnectionEvent

  struct AsyncIterator: AsyncIteratorProtocol {
    let buffer: HomeAssistantConnectionEventBuffer

    mutating func next() async throws -> HomeAssistantConnectionEvent? {
      try await buffer.next()
    }
  }

  let buffer: HomeAssistantConnectionEventBuffer

  func makeAsyncIterator() -> AsyncIterator {
    AsyncIterator(buffer: buffer)
  }
}

actor HomeAssistantConnectionEventBuffer {
  private typealias Waiter = CheckedContinuation<HomeAssistantConnectionEvent?, any Error>

  private var events: [String: HomeAssistantConnectionEvent] = [:]
  private var order: [String] = []
  private var waiter: Waiter?
  private var terminalError: (any Error)?
  private var isFinished = false

  func yield(_ data: Data) throws {
    try yield(.message(data), key: HomeAssistantConnectionEventKey.key(for: data))
  }

  func subscriptionsReady() {
    yield(.subscriptionsReady, key: "subscriptionsReady")
  }

  private func yield(_ event: HomeAssistantConnectionEvent, key: String) {
    guard !isFinished else { return }
    if let waiter {
      self.waiter = nil
      waiter.resume(returning: event)
      return
    }
    if events[key] == nil { order.append(key) }
    events[key] = event
  }

  func next() async throws -> HomeAssistantConnectionEvent? {
    if !order.isEmpty {
      let key = order.removeFirst()
      return events.removeValue(forKey: key)
    }
    if isFinished {
      if let terminalError { throw terminalError }
      return nil
    }
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { waiter = $0 }
    } onCancel: {
      Task { await self.finish(throwing: CancellationError()) }
    }
  }

  func finish(throwing error: (any Error)? = nil) {
    guard !isFinished else { return }
    isFinished = true
    terminalError = error
    events = [:]
    order = []
    let waiter = waiter
    self.waiter = nil
    if let error {
      waiter?.resume(throwing: error)
    } else {
      waiter?.resume(returning: nil)
    }
  }
}

private enum HomeAssistantConnectionEventKey {
  static func key(for data: Data) throws -> String {
    let event = try JSONDecoder().decode(HomeAssistantBufferedEvent.self, from: data)
    return event.coalescingKey
  }
}

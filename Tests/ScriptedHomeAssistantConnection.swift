import Foundation
import XCTest

@testable import Bruce

final class ScriptedHomeAssistantConnector:
  HomeAssistantWebSocketConnecting, @unchecked Sendable
{
  private let lock = NSLock()
  private var connections: [ScriptedHomeAssistantConnection]
  private var storedConnectionCount = 0
  private var storedConnectedURLs: [URL] = []

  init(connections: [ScriptedHomeAssistantConnection]) {
    self.connections = connections
  }

  var connectionCount: Int { lock.withLock { storedConnectionCount } }
  var connectedURLs: [URL] { lock.withLock { storedConnectedURLs } }

  func connect(to url: URL) -> any HomeAssistantWebSocketConnection {
    lock.withLock {
      storedConnectionCount += 1
      storedConnectedURLs.append(url)
      guard !connections.isEmpty else {
        return ScriptedHomeAssistantConnection(authenticationResponse: "auth_invalid")
      }
      return connections.removeFirst()
    }
  }
}

final class ScriptedHomeAssistantConnection:
  HomeAssistantWebSocketConnection, @unchecked Sendable
{
  let socketSnapshotStarted = XCTestExpectation(description: "WebSocket state snapshot requested")
  let authenticationStarted = XCTestExpectation(description: "Authentication started")
  let subscriptionsSent = XCTestExpectation(description: "All subscription requests sent")
  let pingStarted = XCTestExpectation(description: "Application heartbeat sent")
  let cancelled = XCTestExpectation(description: "Connection cancelled")
  private let lock = NSLock()
  private let authenticationResponse: String
  private let socketSnapshot: String?
  private let blocksSocketSnapshot: Bool
  private var pendingSocketSnapshotID: Int?
  private var storedSocketSnapshotCount = 0
  private let blocksAuthentication: Bool
  private let respondsToPing: Bool
  private let blocksSubscriptions: Bool
  private let blocksCommands: Bool
  private let commandSendError: (any Error)?
  private var pendingAuthentication = false
  private var messages: [Result<Data, any Error>] = [
    .success(Data(#"{"type":"auth_required"}"#.utf8))
  ]
  private var continuation: CheckedContinuation<Data, any Error>?
  private var storedSubscriptionCount = 0
  private var storedSubscriptionTypes: [String] = []
  private var storedSubscriptionIDs: [Int] = []
  private var subscriptionExpectations: [Int: XCTestExpectation] = [:]
  private var storedPingCount = 0
  private var storedCommandIDs: [Int] = []
  private var storedCommandTypes: [String] = []
  private var commandExpectations: [Int: XCTestExpectation] = [:]
  private var cancellationRequested = false

  init(
    authenticationResponse: String = "auth_ok",
    socketSnapshot: String? = nil,
    blocksSocketSnapshot: Bool = false,
    initialReceiveError: (any Error)? = nil,
    blocksAuthentication: Bool = false,
    respondsToPing: Bool = true,
    blocksSubscriptions: Bool = false,
    blocksCommands: Bool = false,
    commandSendError: (any Error)? = nil
  ) {
    self.authenticationResponse = authenticationResponse
    self.socketSnapshot = socketSnapshot
    self.blocksSocketSnapshot = blocksSocketSnapshot
    self.blocksAuthentication = blocksAuthentication
    self.respondsToPing = respondsToPing
    self.blocksSubscriptions = blocksSubscriptions
    self.blocksCommands = blocksCommands
    self.commandSendError = commandSendError
    if let initialReceiveError {
      messages = [.failure(initialReceiveError)]
    }
  }

  var socketSnapshotCount: Int { lock.withLock { storedSocketSnapshotCount } }
  var subscriptionCount: Int { lock.withLock { storedSubscriptionCount } }
  var pingCount: Int { lock.withLock { storedPingCount } }
  var commandTypes: [String] { lock.withLock { storedCommandTypes } }
  var commandIDs: [Int] { lock.withLock { storedCommandIDs } }
  var isCancelled: Bool { lock.withLock { cancellationRequested } }

  var subscriptionIDs: [Int] { lock.withLock { storedSubscriptionIDs } }
  var subscriptionTypes: [String] { lock.withLock { storedSubscriptionTypes } }

  func subscriptionSent(at count: Int) -> XCTestExpectation {
    lock.withLock {
      let expectation = XCTestExpectation(description: "Subscription \(count) sent")
      subscriptionExpectations[count] = expectation
      if storedSubscriptionCount >= count { expectation.fulfill() }
      return expectation
    }
  }

  func commandSent(at index: Int) -> XCTestExpectation {
    lock.withLock {
      let expectation = XCTestExpectation(description: "Command \(index) sent")
      commandExpectations[index] = expectation
      if storedCommandIDs.indices.contains(index) {
        expectation.fulfill()
      }
      return expectation
    }
  }

  func send(_ data: Data) async throws {
    guard
      let message = try JSONSerialization.jsonObject(with: data) as? [String: Any],
      let type = message["type"] as? String
    else { throw HomeAssistantAPIError.invalidResponse }
    switch type {
    case "auth":
      sendAuthentication()
    case "subscribe_events":
      try sendSubscription(message)
    case "ping":
      try sendPing(message)
    case "get_states":
      try sendSocketSnapshot(message)
    default:
      try sendCommand(message)
    }
  }

  private func sendAuthentication() {
    if blocksAuthentication {
      lock.withLock { pendingAuthentication = true }
    } else {
      yield(#"{"type":"\#(authenticationResponse)"}"#)
    }
    authenticationStarted.fulfill()
  }

  private func sendSubscription(_ message: [String: Any]) throws {
    guard let id = message["id"] as? Int, let eventType = message["event_type"] as? String else {
      throw HomeAssistantAPIError.invalidResponse
    }
    let count = lock.withLock {
      storedSubscriptionCount += 1
      storedSubscriptionTypes.append(eventType)
      storedSubscriptionIDs.append(id)
      subscriptionExpectations.removeValue(forKey: storedSubscriptionCount)?.fulfill()
      return storedSubscriptionCount
    }
    if !blocksSubscriptions { completeCommand(id: id) }
    if blocksSubscriptions, count == 6 { subscriptionsSent.fulfill() }
  }

  private func sendPing(_ message: [String: Any]) throws {
    guard let id = message["id"] as? Int else {
      throw HomeAssistantAPIError.invalidResponse
    }
    lock.withLock { storedPingCount += 1 }
    pingStarted.fulfill()
    if respondsToPing {
      yield(#"{"id":\#(id),"type":"pong"}"#)
    }
  }

  private func sendSocketSnapshot(_ message: [String: Any]) throws {
    guard let id = message["id"] as? Int else { throw HomeAssistantAPIError.invalidResponse }
    lock.withLock {
      storedSocketSnapshotCount += 1
      if blocksSocketSnapshot { pendingSocketSnapshotID = id }
    }
    if blocksSocketSnapshot {
      socketSnapshotStarted.fulfill()
      return
    }
    if let socketSnapshot {
      completeCommand(id: id, result: socketSnapshot)
    } else {
      completeCommand(id: id, success: false)
    }
  }

  func completeSocketSnapshot() {
    let id = lock.withLock {
      defer { pendingSocketSnapshotID = nil }
      return pendingSocketSnapshotID
    }
    if let id, let socketSnapshot { completeCommand(id: id, result: socketSnapshot) }
  }

  private func sendCommand(_ message: [String: Any]) throws {
    guard let id = message["id"] as? Int, let type = message["type"] as? String else {
      throw HomeAssistantAPIError.invalidResponse
    }
    let expectation = lock.withLock {
      let index = storedCommandIDs.count
      storedCommandIDs.append(id)
      storedCommandTypes.append(type)
      return commandExpectations[index]
    }
    expectation?.fulfill()
    if let commandSendError {
      throw commandSendError
    }
    if !blocksCommands {
      completeCommand(id: id)
    }
  }

  func receive() async throws -> Data {
    try await withCheckedThrowingContinuation { continuation in
      let result: Result<Data, any Error>? = lock.withLock {
        if !messages.isEmpty { return messages.removeFirst() }
        if cancellationRequested { return .failure(CancellationError()) }
        self.continuation = continuation
        return nil
      }
      if let result { continuation.resume(with: result) }
    }
  }

  func completeAuthentication() {
    let shouldComplete = lock.withLock {
      defer { pendingAuthentication = false }
      return pendingAuthentication
    }
    if shouldComplete {
      yield(#"{"type":"\#(authenticationResponse)"}"#)
    }
  }

  func completeCommand(
    id: Int,
    success: Bool = true,
    result: String = "null"
  ) {
    yield(
      #"{"id":\#(id),"type":"result","success":\#(success),"result":\#(result)}"#
    )
  }

  func yield(_ text: String) {
    resolve(.success(Data(text.utf8)))
  }

  func fail(with error: any Error) {
    resolve(.failure(error))
  }

  func cancel() {
    let continuation = lock.withLock {
      if !cancellationRequested { cancelled.fulfill() }
      cancellationRequested = true
      defer { self.continuation = nil }
      return self.continuation
    }
    continuation?.resume(throwing: CancellationError())
  }

  private func resolve(_ result: Result<Data, any Error>) {
    let continuation = lock.withLock {
      guard let continuation else {
        messages.append(result)
        return Optional<CheckedContinuation<Data, any Error>>.none
      }
      self.continuation = nil
      return continuation
    }
    continuation?.resume(with: result)
  }
}

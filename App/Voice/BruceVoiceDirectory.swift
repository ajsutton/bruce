import Foundation
import OSLog

@MainActor
final class BruceVoiceDirectory {
  private struct Load {
    let id: UUID
    let task: Task<Void, Never>
  }

  private static let storageKey = "voiceServers"
  private let defaults: (any PreferenceValues)?
  private let makeClient: (BruceVoiceServer) -> any OpenClawVoiceServing
  private let logger = Logger(subsystem: "net.symphonious.bruce", category: "VoiceDirectory")
  private var clients: [String: any OpenClawVoiceServing] = [:]
  private var loads: [String: Load] = [:]
  let hasStorageError: Bool
  private(set) var accounts: [BruceVoiceAccount]
  var onChange: (() -> Void)?

  init(
    servers: [BruceVoiceServer], defaults: (any PreferenceValues)? = nil,
    makeClient: @escaping (BruceVoiceServer) -> any OpenClawVoiceServing
  ) {
    self.defaults = defaults
    self.makeClient = makeClient
    guard let stored = defaults?.object(forKey: Self.storageKey) else {
      hasStorageError = false
      accounts = servers.map { BruceVoiceAccount(server: $0) }
      return
    }
    do {
      guard let data = stored as? Data else { throw OpenClawVoiceError.accountStorageUnavailable }
      let saved = try JSONDecoder().decode([BruceVoiceServer].self, from: data)
      guard Set(saved.map(\.id)).count == saved.count else {
        throw OpenClawVoiceError.duplicateServer
      }
      hasStorageError = false
      accounts = saved.map { BruceVoiceAccount(server: $0) }
    } catch {
      hasStorageError = true
      accounts = []
      logger.error("Voice servers could not be restored: \(error, privacy: .private)")
    }
  }

  func client(for id: String) -> (any OpenClawVoiceServing)? {
    if let client = clients[id] { return client }
    guard let server = account(id)?.server else { return nil }
    let client = makeClient(server)
    clients[id] = client
    return client
  }

  func account(_ id: String) -> BruceVoiceAccount? {
    accounts.first { $0.id == id }
  }

  func add(_ server: BruceVoiceServer) throws {
    guard account(server.id) == nil else { throw OpenClawVoiceError.duplicateServer }
    try save(accounts + [BruceVoiceAccount(server: server, status: .signedOut)])
  }

  func remove(_ id: String) throws {
    try save(accounts.filter { $0.id != id })
    clients[id] = nil
  }

  func prepare(force: Bool = false) {
    for account in accounts where shouldLoad(account.status, force: force) {
      load(account.id)
    }
  }

  private func shouldLoad(_ status: BruceVoiceAccount.Status, force: Bool) -> Bool {
    switch status {
    case .unchecked, .unavailable: true
    case .ready, .slackLinkRequired, .noAccess: force
    case .loading, .signingIn, .signedOut, .signInRequired, .signingOut: false
    }
  }

  func load(_ id: String, signIn: BruceVoiceSignIn? = nil) {
    guard loads[id] == nil, let account = account(id), account.status != .signingOut,
      let client = client(for: id)
    else { return }
    let operation = UUID()
    let task = Task { [weak self] in
      guard let self else { return }
      await self.loadRoster(account: account, operation: operation, client: client, signIn: signIn)
    }
    loads[id] = Load(id: operation, task: task)
    update(id) { $0.status = signIn == nil ? .loading : .signingIn }
  }

  func cancel(_ id: String) -> Task<Void, Never>? {
    guard let load = loads.removeValue(forKey: id) else { return nil }
    load.task.cancel()
    let client = clients[id]
    update(id) {
      $0.agents = []
      if $0.status == .signingIn, let client {
        do {
          $0.hasSavedSession = try client.hasSavedSession()
          $0.status = $0.hasSavedSession ? .signInRequired : .signedOut
        } catch {
          logger.error(
            "Voice sign-in cancellation could not read credentials: \(error, privacy: .private)")
          $0.status = .unavailable
        }
      } else {
        $0.status = .unchecked
      }
    }
    return load.task
  }

  func cancelAll() -> [Task<Void, Never>] {
    Array(loads.keys).compactMap { cancel($0) }
  }

  func markCallFailure(_ id: String, status: BruceVoiceAccount.Status) {
    guard account(id)?.status != .signingOut else { return }
    _ = cancel(id)
    update(id) {
      $0.agents = []
      $0.status = status
    }
  }

  func beginSignOut(_ id: String) -> Task<Void, Never>? {
    let previous = cancel(id)
    update(id) {
      $0.agents = []
      $0.status = .signingOut
    }
    return previous
  }

  func finishSignOut(_ id: String, succeeded: Bool) {
    update(id) {
      $0.status = succeeded ? .signedOut : .unavailable
      if succeeded { $0.hasSavedSession = false }
    }
  }

  private func loadRoster(
    account: BruceVoiceAccount, operation: UUID, client: any OpenClawVoiceServing,
    signIn: BruceVoiceSignIn?
  ) async {
    let id = account.id
    do {
      try Task.checkCancellation()
      let hasSession = try client.hasSavedSession()
      guard hasSession || signIn != nil else {
        finishLoad(id, operation: operation, status: .signedOut, hasSession: false)
        return
      }
      let agents = try await client.agents { url in
        try Task.checkCancellation()
        guard let signIn else { throw OpenClawVoiceError.signInRequired }
        try signIn(url)
      }
      try Task.checkCancellation()
      let routed = agents.map { agent in
        var agent = agent
        agent.serverID = account.server.routingID
        return agent
      }
      finishLoad(id, operation: operation, status: .ready, hasSession: true, agents: routed)
    } catch {
      guard !Task.isCancelled else { return }
      logger.error("Voice roster request failed: \(error, privacy: .private)")
      finishLoad(
        id, operation: operation, status: Self.status(for: error),
        hasSession: (try? client.hasSavedSession()) ?? account.hasSavedSession)
    }
  }

  private static func status(for error: any Error) -> BruceVoiceAccount.Status {
    switch error {
    case OpenClawVoiceError.signInRequired: .signInRequired
    case OpenClawVoiceError.slackLinkRequired: .slackLinkRequired
    case OpenClawVoiceError.agentAccessDenied: .noAccess
    default: .unavailable
    }
  }

  private func finishLoad(
    _ id: String, operation: UUID, status: BruceVoiceAccount.Status, hasSession: Bool,
    agents: [OpenClawAgent] = []
  ) {
    guard loads[id]?.id == operation else { return }
    loads[id] = nil
    update(id) {
      $0.status = status
      $0.hasSavedSession = hasSession
      $0.agents = agents
    }
  }

  private func update(_ id: String, change: (inout BruceVoiceAccount) -> Void) {
    guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
    change(&accounts[index])
    onChange?()
  }

  private func save(_ accounts: [BruceVoiceAccount]) throws {
    guard !hasStorageError else { throw OpenClawVoiceError.accountStorageUnavailable }
    defaults?.set(try JSONEncoder().encode(accounts.map(\.server)), forKey: Self.storageKey)
    self.accounts = accounts
    onChange?()
  }
}

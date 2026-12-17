import Foundation

@MainActor
protocol OpenClawVoiceServing: AnyObject {
  var onDisconnect: (() -> Void)? { get set }
  func hasSavedSession() throws -> Bool
  func agents(signIn: @escaping @MainActor (URL, Bool) async throws -> Void) async throws
    -> [OpenClawAgent]
  func connect(signIn: @escaping @MainActor (URL, Bool) async throws -> Void) async throws
  func start(agentID: String, offer: String) async throws -> String
  func connected()
  func close() async throws
  func logOut() throws
}

extension OpenClawVoiceServing {
  func hasSavedSession() throws -> Bool { true }
}

@MainActor
final class OpenClawVoiceClient: OpenClawVoiceServing {
  private let gateway = OpenClawGateway()
  private let authentication: BruceVoiceAccess
  private var access: CloudflareAccessSession?
  private let talk: OpenClawTalkTransaction

  init(server: BruceVoiceServer) {
    authentication = BruceVoiceAccess(server: server)
    talk = OpenClawTalkTransaction(gateway: gateway)
    gateway.onTalkEvent = { [weak self] event in
      guard let self, self.talk.closes(event) else { return }
      self.onDisconnect?()
    }
  }

  var onDisconnect: (() -> Void)? {
    didSet { gateway.onDisconnect = onDisconnect }
  }

  func agents(signIn: @escaping @MainActor (URL, Bool) async throws -> Void) async throws
    -> [OpenClawAgent]
  {
    let access = try await authentication.session(signIn: signIn)
    let rosterGateway = OpenClawGateway()
    defer { rosterGateway.close() }
    try await rosterGateway.connect(
      access: access, identity: OpenClawDeviceIdentity(credentials: authentication.credentials))
    struct Roster: Decodable { let agents: [OpenClawAgent] }
    return try await rosterGateway.call("agents.list").decode(Roster.self).agents
  }

  func connect(signIn: @escaping @MainActor (URL, Bool) async throws -> Void) async throws {
    if let access {
      do { try access.validate() } catch { self.access = nil }
    }
    if access == nil { access = try await authentication.session(signIn: signIn) }
    guard let access else { throw OpenClawVoiceError.signInRequired }
    do {
      try await gateway.connect(
        access: access, identity: OpenClawDeviceIdentity(credentials: authentication.credentials))
      try await talk.reconcile()
    } catch {
      if !Task.isCancelled, !(error is CancellationError) { self.access = nil }
      gateway.close()
      throw error
    }
  }

  func start(agentID: String, offer: String) async throws -> String {
    guard let access else { throw OpenClawVoiceError.signInRequired }
    do {
      return try await talk.start(agentID: agentID, offer: offer, access: access)
    } catch {
      if !Task.isCancelled, !(error is CancellationError) { self.access = nil }
      throw error
    }
  }

  func connected() { talk.connected() }

  func close() async throws {
    defer {
      gateway.close()
      access = nil
    }
    try await talk.close()
  }

  func hasSavedSession() throws -> Bool { try authentication.hasSavedSession() }

  func logOut() throws {
    access = nil
    gateway.close()
    try authentication.logOut()
  }
}

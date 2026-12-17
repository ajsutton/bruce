import Foundation

@MainActor
struct BruceVoiceAccess {
  let server: BruceVoiceServer
  let client: CloudflareAccessClient
  let credentials: OpenClawCredentialStore

  init(server: BruceVoiceServer, client: CloudflareAccessClient = CloudflareAccessClient()) {
    self.server = server
    self.client = client
    credentials = OpenClawCredentialStore(serverID: server.routingID)
  }

  func hasSavedSession() throws -> Bool {
    try credentials.load("access-session") != nil
  }

  func session(
    signIn: @escaping BruceVoiceSignIn
  ) async throws -> CloudflareAccessSession {
    let saved = try savedSession()
    if let session = try await authorizeIfChallenged(saved: saved, signIn: signIn) {
      try Task.checkCancellation()
      try credentials.save(JSONEncoder().encode(session), account: "access-session")
      return session
    }
    guard let saved else { throw OpenClawVoiceError.signInRequired }
    return saved
  }

  func authorizeIfChallenged(
    saved: CloudflareAccessSession?, signIn: @escaping BruceVoiceSignIn
  ) async throws -> CloudflareAccessSession? {
    guard let application = try await client.discover(gatewayURL: server.origin, session: saved)
    else { return nil }
    return try await CloudflareAccessTransfer(client: client).signIn(
      application: application, openBrowser: signIn)
  }

  func logOut() throws {
    try credentials.delete("access-session")
  }

  private func savedSession() throws -> CloudflareAccessSession? {
    guard let data = try credentials.load("access-session"),
      let session = try? JSONDecoder().decode(CloudflareAccessSession.self, from: data),
      session.origin == (try CloudflareAccessOrigin(server.origin))
    else { return nil }
    do { try session.validate() } catch { return nil }
    return session
  }
}

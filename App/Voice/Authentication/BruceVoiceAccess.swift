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
    signIn: @escaping @MainActor (URL, Bool) async throws -> Void
  ) async throws -> CloudflareAccessSession {
    let saved = try savedSession()
    if let application = try await client.discover(gatewayURL: server.origin, session: saved) {
      try await signIn(application.origin.url, true)
      let session = try await CloudflareAccessTransfer(client: client).signIn(
        application: application
      ) { url in
        try await signIn(url, false)
      }
      try Task.checkCancellation()
      try credentials.save(JSONEncoder().encode(session), account: "access-session")
      return session
    }
    guard let saved else { throw OpenClawVoiceError.signInRequired }
    return saved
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

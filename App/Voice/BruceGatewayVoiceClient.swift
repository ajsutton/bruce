import Foundation
import ImageIO

@MainActor
final class BruceGatewayVoiceClient: OpenClawVoiceServing {
  private struct Roster: Decodable {
    let agents: [String]
    let displayNames: [String: String]?
    let avatarUrls: [String: String]?
  }

  private struct Failure: Decodable {
    let error: String
  }

  private struct Start: Encodable {
    let agent: String
    let offer: String
  }

  private struct Reply: Decodable {
    let answer: String?
    let error: String?
  }

  var onDisconnect: (() -> Void)?
  private let authentication: BruceVoiceAccess
  private let session = CloudflareAccessClient.session(resourceTimeout: 7 * 24 * 60 * 60)
  private var access: CloudflareAccessSession?
  private var socket: URLSessionWebSocketTask?
  private var receiver: Task<Void, Never>?
  private let heartbeat = VoiceSocketHeartbeat()

  init(server: BruceVoiceServer) {
    authentication = BruceVoiceAccess(server: server)
  }

  deinit { session.invalidateAndCancel() }

  func hasSavedSession() throws -> Bool { try authentication.hasSavedSession() }

  func agents(signIn: @escaping BruceVoiceSignIn) async throws
    -> [OpenClawAgent]
  {
    let access = try await authentication.session(signIn: signIn)
    let url = access.origin.url.appending(path: "voice/agents")
    let (data, response) = try await authentication.client.request(
      Self.request(url: url, access: access), CloudflareAccessClient.maximumResponseBytes)
    return try Self.decodeRoster(data, response: response, origin: access.origin)
  }

  static func decodeRoster(_ data: Data, response: HTTPURLResponse, origin: CloudflareAccessOrigin)
    throws -> [OpenClawAgent]
  {
    guard response.statusCode == 200 else {
      if response.statusCode == 401 || CloudflareAccessClient.isChallenge(response, origin: origin)
      {
        throw OpenClawVoiceError.signInRequired
      }
      if response.statusCode == 403 {
        switch (try? JSONDecoder().decode(Failure.self, from: data))?.error {
        case "voice_slack_link_required": throw OpenClawVoiceError.slackLinkRequired
        case "voice_agent_admission_denied": throw OpenClawVoiceError.agentAccessDenied
        default: break
        }
      }
      throw OpenClawVoiceError.unavailable
    }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let roster = try decoder.decode(Roster.self, from: data)
    var ids = Set<String>()
    return roster.agents.filter { ids.insert($0).inserted }.map { id in
      OpenClawAgent(
        id: id, name: roster.displayNames?[id], identity: nil,
        gatewayAvatarURL: BruceGatewayAvatar.url(roster.avatarUrls?[id], origin: origin))
    }
  }

  func avatar(at url: URL) async throws -> CGImage? {
    guard let access = try authentication.savedSession() else { return nil }
    return try await Self.avatar(at: url, access: access, client: authentication.client)
  }

  static func avatar(
    at url: URL, access: CloudflareAccessSession, client: CloudflareAccessClient
  ) async throws -> CGImage? {
    guard url.scheme?.lowercased() == "https" else { return nil }
    let request = try Self.request(url: url, access: access)
    return try await BruceGatewayAvatar.image(for: request, client: client)
  }

  func connect(signIn: @escaping BruceVoiceSignIn) async throws {
    access = try await authentication.session(signIn: signIn)
  }

  func start(agentID: String, offer: String) async throws -> String {
    guard let access,
      var components = URLComponents(url: access.origin.url, resolvingAgainstBaseURL: false)
    else { throw OpenClawVoiceError.signInRequired }
    components.scheme = "wss"
    components.path = "/voice/call"
    guard let url = components.url else { throw OpenClawVoiceError.protocolFailure }

    let data = try JSONEncoder().encode(Start(agent: agentID, offer: offer))
    guard let message = String(data: data, encoding: .utf8) else {
      throw OpenClawVoiceError.protocolFailure
    }
    let socket = session.webSocketTask(with: try Self.request(url: url, access: access))
    socket.maximumMessageSize = 64 * 1024
    self.socket = socket
    socket.resume()
    do {
      let reply = try await withTaskCancellationHandler {
        try await socket.send(.string(message))
        return try JSONDecoder().decode(Reply.self, from: await Self.receive(socket))
      } onCancel: {
        socket.cancel(with: .goingAway, reason: nil)
      }
      try Task.checkCancellation()
      if let error = reply.error { throw OpenClawVoiceError.gateway(error) }
      guard let answer = reply.answer else { throw OpenClawVoiceError.protocolFailure }
      watchForEnd(socket)
      heartbeat.start(for: socket) { [weak self] in self?.socketEnded(socket) }
      return answer
    } catch {
      let response = socket.response as? HTTPURLResponse
      clearSocket()
      if let response,
        response.statusCode == 401
          || CloudflareAccessClient.isChallenge(response, origin: access.origin)
      {
        throw OpenClawVoiceError.signInRequired
      }
      throw error
    }
  }

  func connected() {}

  func close() async throws {
    clearSocket()
    access = nil
  }

  private func clearSocket() {
    receiver?.cancel()
    receiver = nil
    heartbeat.stop()
    socket?.cancel(with: .normalClosure, reason: nil)
    socket = nil
  }

  func logOut() throws { try authentication.logOut() }

  private func watchForEnd(_ socket: URLSessionWebSocketTask) {
    receiver = Task { [weak self] in
      // The only message after the answer is the remote end event. A closed socket also ends it.
      _ = try? await Self.receive(socket)
      guard !Task.isCancelled else { return }
      self?.socketEnded(socket)
    }
  }

  private func socketEnded(_ socket: URLSessionWebSocketTask) {
    guard self.socket === socket else { return }
    clearSocket()
    onDisconnect?()
  }

  private static func request(url: URL, access: CloudflareAccessSession) throws -> URLRequest {
    guard let token = access.authorizationHeader(for: url) else {
      throw OpenClawVoiceError.signInRequired
    }
    var request = URLRequest(url: url)
    request.setValue(token, forHTTPHeaderField: "Cf-Access-Token")
    request.setValue(CloudflareAccessClient.userAgent, forHTTPHeaderField: "User-Agent")
    return request
  }

  private static func receive(_ socket: URLSessionWebSocketTask) async throws -> Data {
    switch try await socket.receive() {
    case .data(let data): return data
    case .string(let string): return Data(string.utf8)
    @unknown default: throw OpenClawVoiceError.protocolFailure
    }
  }
}

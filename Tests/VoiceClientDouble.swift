import Foundation
import ImageIO

@testable import Bruce

@MainActor
final class VoiceClientDouble: OpenClawVoiceServing {
  var onDisconnect: (() -> Void)?
  var savedSession = true
  var failsSessionRead = false
  var roster: [OpenClawAgent] = []
  var startedAgents: [String] = []
  var logoutCount = 0
  var failsLogout = false
  var closeCount = 0
  var blocksClose = false
  var onClose: (() -> Void)?
  var finishClose: (() -> Void)?
  var failsRoster = false
  var blocksRoster = false
  var onRoster: (() -> Void)?
  var finishRoster: (() -> Void)?
  var rosterCount = 0
  var connectCount = 0
  var connectSignInURL: URL?
  var signInURL: URL?

  var gatewayAvatarImage: CGImage?
  private(set) var avatarRequests: [URL] = []

  func avatar(at url: URL) async throws -> CGImage? {
    avatarRequests.append(url)
    return gatewayAvatarImage
  }

  func hasSavedSession() throws -> Bool {
    if failsSessionRead { throw CloudflareAccessError.storageFailed }
    return savedSession
  }

  func agents(signIn: @escaping BruceVoiceSignIn) async throws
    -> [OpenClawAgent]
  {
    rosterCount += 1
    if failsRoster { throw OpenClawVoiceError.unavailable }
    if let signInURL { try signIn(signInURL) }
    if blocksRoster {
      await withCheckedContinuation { continuation in
        finishRoster = { continuation.resume() }
        onRoster?()
      }
    }
    return roster
  }

  func connect(signIn: @escaping BruceVoiceSignIn) async throws {
    connectCount += 1
    if let connectSignInURL { try signIn(connectSignInURL) }
  }

  func start(agentID: String, offer: String) async throws -> String {
    startedAgents.append(agentID)
    return "answer"
  }

  func logOut() throws {
    logoutCount += 1
    if failsLogout { throw CloudflareAccessError.storageFailed }
  }

  func connected() {}
  func close() async throws {
    closeCount += 1
    if blocksClose {
      await withCheckedContinuation { continuation in
        finishClose = { continuation.resume() }
        onClose?()
      }
    }
  }
}

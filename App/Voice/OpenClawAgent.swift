import Foundation

struct OpenClawAgent: Decodable, Equatable, Sendable {
  struct Identity: Decodable, Equatable, Sendable {
    var name: String?
    var avatarUrl: String?
    var emoji: String?
  }

  enum Avatar: Hashable, Sendable {
    case openClaw(String)
    case gateway(URL, accountID: String)
  }

  struct Key: Hashable, Sendable {
    let agentID: String
    var serverID: String?

    var accountID: String { serverID ?? BruceVoiceServer.legacyID }
  }

  private enum CodingKeys: String, CodingKey { case id, name, identity }

  let id: String
  var serverID: String?
  var key: Key { Key(agentID: id, serverID: serverID) }
  var name: String?
  var identity: Identity?
  var gatewayAvatarURL: URL?

  var avatar: Avatar? {
    if let gatewayAvatarURL { return .gateway(gatewayAvatarURL, accountID: key.accountID) }
    return identity?.avatarUrl.map(Avatar.openClaw)
  }

  var displayName: String { name ?? identity?.name ?? id }

  func serverName(among agents: [Self]) -> String? {
    guard
      agents.contains(where: {
        $0.key.accountID != key.accountID
          && $0.displayName.localizedCaseInsensitiveCompare(displayName) == .orderedSame
      })
    else { return nil }
    return BruceVoiceServer(address: key.accountID, kind: .gateway)?.name
  }

  var embeddedAvatar: Data? {
    guard let value = identity?.avatarUrl,
      value.hasPrefix("data:image/"), value.utf8.count <= 8_000_000,
      let separator = value.range(of: ";base64,")
    else { return nil }
    return Data(base64Encoded: String(value[separator.upperBound...]))
  }
}

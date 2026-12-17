import Foundation

struct BruceVoiceServer: Codable, Identifiable, Equatable {
  enum Kind: String, Codable, CaseIterable {
    case gateway, openClaw
  }

  let origin: URL
  let kind: Kind

  var id: String { origin.absoluteString }
  var name: String {
    origin.host(percentEncoded: false).map { host in
      origin.port.map { "\(host):\($0)" } ?? host
    } ?? id
  }

  static let legacyID = "https://bruce.thesuttons.name"
  static let defaults = Self(address: legacyID, kind: .openClaw).map { [$0] } ?? []

  var routingID: String? { id == Self.legacyID ? nil : id }

  private init(origin: URL, kind: Kind) {
    self.origin = origin
    self.kind = kind
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let origin = try container.decode(URL.self, forKey: .origin)
    let kind = try container.decode(Kind.self, forKey: .kind)
    guard let server = Self(address: origin.absoluteString, kind: kind) else {
      throw DecodingError.dataCorruptedError(
        forKey: .origin, in: container, debugDescription: "Expected an HTTPS origin")
    }
    self = server
  }

  init?(address: String, kind: Kind) {
    let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
    let urlString = address.contains("://") ? address : "https://" + address
    guard var components = URLComponents(string: urlString),
      components.scheme?.lowercased() == "https",
      let host = components.host?.lowercased(), !host.isEmpty, !host.hasSuffix("."),
      components.user == nil, components.password == nil,
      components.query == nil, components.fragment == nil,
      components.path.isEmpty || components.percentEncodedPath == "/",
      components.port.map({ (1...65535).contains($0) }) ?? true
    else { return nil }
    components.scheme = "https"
    components.host = host
    components.path = ""
    if components.port == 443 { components.port = nil }
    guard let origin = components.url, (try? CloudflareAccessOrigin(origin)) != nil else {
      return nil
    }
    self.init(origin: origin, kind: kind)
  }
}

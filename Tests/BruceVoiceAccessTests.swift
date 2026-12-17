import Security
import XCTest

@testable import Bruce

@MainActor
final class BruceVoiceAccessTests: XCTestCase {
  func testSignInOpensOnlyTheCloudflareApprovalPage() async throws {
    let server = try XCTUnwrap(BruceVoiceServer(address: "voice-approval.invalid", kind: .gateway))
    let metadata = try authority(host: server.name)
    let client = CloudflareAccessClient { request, _ in
      let url = try XCTUnwrap(request.url)
      switch (url.host, request.httpMethod) {
      case (server.name, "HEAD"):
        return try Self.response(url, status: 200, headers: ["Cf-Access-Metadata": metadata.token])
      case (server.name, _):
        return try Self.response(url, status: 302, headers: ["Location": "/cdn-cgi/access/login"])
      case ("fixture.cloudflareaccess.com", _):
        return try Self.response(url, status: 200, body: metadata.keys)
      case ("login.cloudflareaccess.org", _):
        return try Self.response(url, status: 503)
      default:
        throw CloudflareAccessError.connectionFailed
      }
    }
    let access = BruceVoiceAccess(server: server, client: client)
    var opened: [URL] = []

    do {
      _ = try await access.authorizeIfChallenged(saved: nil) { opened.append($0) }
      XCTFail("The fixture transfer service must end the attempt")
    } catch CloudflareAccessError.loginFailed {
      XCTAssertEqual(opened.map(\.host), [server.name])
      XCTAssertEqual(opened.map(\.path), ["/cdn-cgi/access/cli"])
    }
  }

  nonisolated private static func response(
    _ url: URL, status: Int, headers: [String: String]? = nil, body: Data = Data()
  ) throws -> (Data, HTTPURLResponse) {
    let response = try XCTUnwrap(
      HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers))
    return (body, response)
  }

  private func authority(host: String) throws -> (token: String, keys: Data) {
    let key = try XCTUnwrap(
      SecKeyCreateRandomKey(
        [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048] as CFDictionary, nil))
    let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(key))
    let der = try XCTUnwrap(SecKeyCopyExternalRepresentation(publicKey, nil) as Data?)
    // A 2048-bit RSA public key has a leading sign byte on its PKCS#1 modulus.
    let modulusHeader: [UInt8] = [0x30, 0x82, 0x01, 0x0a, 0x02, 0x82, 0x01, 0x01, 0x00]
    let exponent: [UInt8] = [0x02, 0x03, 0x01, 0x00, 0x01]
    guard der.count == modulusHeader.count + 256 + exponent.count,
      der.starts(with: modulusHeader), der.suffix(exponent.count).elementsEqual(exponent)
    else { throw CloudflareAccessError.invalidSession }
    let modulus = Data(der.dropFirst(modulusHeader.count).dropLast(exponent.count))
    let header = Data(#"{"alg":"RS256","kid":"fixture"}"#.utf8)
    let payload = try JSONSerialization.data(withJSONObject: [
      "type": "match",
      "hostname": host,
      "auth_domain": "fixture.cloudflareaccess.com",
      "aud": "voice-test",
      "iat": Date().timeIntervalSince1970,
    ])
    let message = base64URL(header) + "." + base64URL(payload)
    let signature = try XCTUnwrap(
      SecKeyCreateSignature(
        key, .rsaSignatureMessagePKCS1v15SHA256, Data(message.utf8) as CFData, nil)
        as Data?)
    let keys = try JSONSerialization.data(withJSONObject: [
      "keys": [["kid": "fixture", "kty": "RSA", "n": base64URL(modulus), "e": "AQAB"]]
    ])
    return (message + "." + base64URL(signature), keys)
  }

  private func base64URL(_ data: Data) -> String {
    data.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }
}

import ImageIO
import XCTest

@testable import Bruce

@MainActor
final class BruceGatewayVoiceClientTests: XCTestCase {
  func testAgentIDsUseDisplayNamesWhenProvided() throws {
    let payload = #"{"agents":["house","family"],"display_names":{"house":"The House"}}"#
    let agents = try decode(payload, status: 200)

    XCTAssertEqual(agents.map(\.id), ["house", "family"])
    XCTAssertEqual(agents.map(\.displayName), ["The House", "family"])
  }

  func testLegacyGatewayRosterRemainsReadable() throws {
    let agents = try decode(#"{"agents":["house"]}"#, status: 200)

    XCTAssertEqual(agents.map(\.displayName), ["house"])
    XCTAssertNil(agents.first?.avatar)
  }

  func testGatewayAvatarPathsResolveAgainstTheAccountOriginAndKeepTheirVersion() throws {
    let payload = """
      {"agents":["bruce","family"],"avatar_urls":{"bruce":"/settings/icons/akubra.svg?v=2"}}
      """
    let agents = try decode(payload, status: 200)

    XCTAssertEqual(
      agents.map(\.gatewayAvatarURL?.absoluteString),
      [
        "https://gateway.example/settings/icons/akubra.svg?v=2", nil,
      ])
  }

  func testInvalidAvatarURLsLeaveTheirAgentsInTheRoster() throws {
    let payload = """
      {"agents":["external","insecure","credentialed","socket"],"avatar_urls":{
        "external":"//other.example/avatar.png",
        "insecure":"http://gateway.example/avatar.png",
        "credentialed":"https://name@gateway.example/avatar.png",
        "socket":"wss://gateway.example/avatar.png"
      }}
      """
    let agents = try decode(payload, status: 200)

    XCTAssertEqual(agents.map(\.id), ["external", "insecure", "credentialed", "socket"])
    XCTAssertTrue(agents.allSatisfy { $0.gatewayAvatarURL == nil })
  }

  func testProtectedGatewayAvatarDownloadsAndDecodesTheInlineRaster() async throws {
    let url = try XCTUnwrap(URL(string: "https://gateway.example/settings/icons/akubra.svg?v=2"))
    let access = try accessSession()
    let webp = "UklGRhwAAABXRUJQVlA4TA8AAAAvAAAAAAcQ/Y/+ByKi/wEA"
    let svg = """
      <svg xmlns="http://www.w3.org/2000/svg" width="1" height="1" viewBox="0 0 1 1">
        <image width="1" height="1" href="data:image/webp;base64,\(webp)"/>
      </svg>
      """
    let client = CloudflareAccessClient { request, maximumBytes in
      XCTAssertEqual(request.url, url)
      XCTAssertEqual(request.value(forHTTPHeaderField: "Cf-Access-Token"), "fixture-token")
      XCTAssertEqual(maximumBytes, CloudflareAccessClient.maximumResponseBytes)
      let response = try XCTUnwrap(
        HTTPURLResponse(
          url: url, statusCode: 200, httpVersion: nil,
          headerFields: ["Content-Type": "image/svg+xml"]))
      return (Data(svg.utf8), response)
    }

    let image = try await BruceGatewayVoiceClient.avatar(at: url, access: access, client: client)

    XCTAssertEqual(image?.width, 1)
    XCTAssertEqual(image?.height, 1)
  }

  func testGatewayDoesNotLoadExternalImagesFromTheSVGWrapper() async throws {
    let svg = """
      <svg xmlns="http://www.w3.org/2000/svg" width="1" height="1">
        <image width="1" height="1" href="https://other.example/avatar.webp"/>
      </svg>
      """

    let image = try await loadSVG(svg)

    XCTAssertNil(image)
  }

  func testGatewayRejectsSVGWithActiveMarkupAlongsideAnInlineImage() async throws {
    let svg = """
      <svg xmlns="http://www.w3.org/2000/svg" width="1" height="1">
        <image width="1" height="1" href="data:image/webp;base64,UklGRhwAAABXRUJQVlA4TA8AAAAvAAAAAAcQ/Y/+ByKi/wEA"/>
        <script>ignored</script>
      </svg>
      """

    let image = try await loadSVG(svg)

    XCTAssertNil(image)
  }

  func testProtectedGatewayAvatarNeverSendsCredentialsToAnotherOrigin() async throws {
    let url = try XCTUnwrap(URL(string: "https://other.example/avatar.png"))
    let client = CloudflareAccessClient { _, _ in
      XCTFail("An avatar request must stay on its Gateway origin")
      throw CloudflareAccessError.connectionFailed
    }
    do {
      _ = try await BruceGatewayVoiceClient.avatar(at: url, access: accessSession(), client: client)
      XCTFail("An avatar on another origin must be rejected")
    } catch OpenClawVoiceError.signInRequired {}
  }

  func testGatewayRejectsAnAvatarRedirectResponse() async throws {
    let url = try XCTUnwrap(URL(string: "https://gateway.example/avatar.svg"))
    let client = CloudflareAccessClient { _, _ in
      let response = try XCTUnwrap(
        HTTPURLResponse(
          url: url, statusCode: 302, httpVersion: nil,
          headerFields: ["Location": "https://other.example/avatar.svg"]))
      return (Data(), response)
    }

    let image = try await BruceGatewayVoiceClient.avatar(
      at: url, access: accessSession(), client: client)

    XCTAssertNil(image)
  }

  func testGatewayDistinguishesMissingLinkFromMissingPermission() throws {
    XCTAssertThrowsError(try decode(#"{"error":"voice_slack_link_required"}"#, status: 403)) {
      guard case OpenClawVoiceError.slackLinkRequired = $0 else {
        return XCTFail("Expected a missing identity link, got \($0)")
      }
    }
    XCTAssertThrowsError(try decode(#"{"error":"voice_agent_admission_denied"}"#, status: 403)) {
      guard case OpenClawVoiceError.agentAccessDenied = $0 else {
        return XCTFail("Expected denied agent admission, got \($0)")
      }
    }
  }

  private func loadSVG(_ svg: String) async throws -> CGImage? {
    let url = try XCTUnwrap(URL(string: "https://gateway.example/avatar.svg"))
    let client = CloudflareAccessClient { _, _ in
      let response = try XCTUnwrap(
        HTTPURLResponse(
          url: url, statusCode: 200, httpVersion: nil,
          headerFields: ["Content-Type": "image/svg+xml"]))
      return (Data(svg.utf8), response)
    }
    return try await BruceGatewayVoiceClient.avatar(
      at: url, access: accessSession(), client: client)
  }

  private func accessSession() throws -> CloudflareAccessSession {
    let url = try XCTUnwrap(URL(string: "https://gateway.example"))
    let issuer = try XCTUnwrap(URL(string: "https://fixture.cloudflareaccess.com"))
    let app = try CloudflareAccessApplication(
      origin: CloudflareAccessOrigin(url), issuer: issuer, audience: "fixture")
    return CloudflareAccessSession(
      application: app, subject: "fixture", token: "fixture-token", expiresAt: .distantFuture)
  }

  private func decode(_ payload: String, status: Int) throws -> [OpenClawAgent] {
    let url = try XCTUnwrap(URL(string: "https://gateway.example/voice/agents"))
    let response = try XCTUnwrap(
      HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
    return try BruceGatewayVoiceClient.decodeRoster(
      Data(payload.utf8), response: response, origin: CloudflareAccessOrigin(url))
  }
}

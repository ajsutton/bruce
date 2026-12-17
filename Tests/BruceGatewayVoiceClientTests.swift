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

  private func decode(_ payload: String, status: Int) throws -> [OpenClawAgent] {
    let url = try XCTUnwrap(URL(string: "https://gateway.example/voice/agents"))
    let response = try XCTUnwrap(
      HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
    return try BruceGatewayVoiceClient.decodeRoster(
      Data(payload.utf8), response: response, origin: CloudflareAccessOrigin(url))
  }
}

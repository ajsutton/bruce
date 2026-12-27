import Foundation
import XCTest

@testable import Bruce

final class HomeAssistantBatteryControlClientTests: XCTestCase {
  func testStartSendsOneTimedOverrideAction() async throws {
    let fixture = SessionFixture()
    let session = fixture.makeSession(apiResponses: [
      .success(try states(active: "off", now: fixture.now), statusCode: 200),
      .success(Data("[]".utf8), statusCode: 200),
    ])
    try await session.install(fixture.credentials())
    let client = HomeAssistantAPIClient(session: session, now: { [now = fixture.now] in now })
    try await client.performBatteryControl(.start(mode: .discharge, minutes: 60, powerLimit: 3.5))
    XCTAssertEqual(
      fixture.apiLoader.requests.map { $0.url?.path },
      [
        "/api/states", "/api/services/sigen_mysigen/start_battery_override",
      ])
    let request = try XCTUnwrap(fixture.apiLoader.requests.last)
    let body = try XCTUnwrap(
      JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any])
    XCTAssertEqual(body["mode"] as? String, "discharging")
    XCTAssertEqual(body["duration"] as? Int, 60)
    XCTAssertEqual(body["power_limit"] as? Double, 3.5)
  }

  func testCancellationChecksTheCurrentOverrideBeforeWriting() async throws {
    let fixture = SessionFixture()
    let end = fixture.now.addingTimeInterval(3600)
    let session = fixture.makeSession(apiResponses: [
      .success(
        try states(active: "on", now: fixture.now, mode: "charging", end: end), statusCode: 200)
    ])
    try await session.install(fixture.credentials())
    let client = HomeAssistantAPIClient(session: session, now: { [now = fixture.now] in now })
    do {
      try await client.performBatteryControl(.cancel(.init(mode: .hold, endsAt: end, source: nil)))
      XCTFail("A different override must not be cancelled")
    } catch HomeAssistantAPIError.staleOperation {
      XCTAssertEqual(fixture.apiLoader.requests.map { $0.url?.path }, ["/api/states"])
    }
  }

  func testCancelUsesTheSigenergyAction() async throws {
    let fixture = SessionFixture()
    let end = fixture.now.addingTimeInterval(3600)
    let session = fixture.makeSession(apiResponses: [
      .success(
        try states(active: "on", now: fixture.now, mode: "hold_battery", end: end), statusCode: 200),
      .success(Data("[]".utf8), statusCode: 200),
    ])
    try await session.install(fixture.credentials())
    let client = HomeAssistantAPIClient(session: session, now: { [now = fixture.now] in now })
    try await client.performBatteryControl(.cancel(.init(mode: .hold, endsAt: end, source: nil)))
    XCTAssertEqual(
      fixture.apiLoader.requests.map { $0.url?.path },
      [
        "/api/states", "/api/services/sigen_mysigen/cancel_battery_override",
      ])
  }

  func testAutoExportWritesTheActualHelper() async throws {
    let fixture = SessionFixture()
    let session = fixture.makeSession(apiResponses: [
      .success(try states(active: "off", now: fixture.now), statusCode: 200),
      .success(Data("[]".utf8), statusCode: 200),
    ])
    try await session.install(fixture.credentials())
    let client = HomeAssistantAPIClient(session: session, now: { [now = fixture.now] in now })
    try await client.performBatteryControl(.setAutoExport(true))
    XCTAssertEqual(
      fixture.apiLoader.requests.map { $0.url?.path },
      [
        "/api/states", "/api/services/input_boolean/turn_on",
      ])
    let request = try XCTUnwrap(fixture.apiLoader.requests.last)
    let body = try JSONDecoder().decode(
      [String: String].self, from: try XCTUnwrap(request.httpBody))
    XCTAssertEqual(body, ["entity_id": "input_boolean.amber_battery_export_enabled"])
  }

  func testReplacementAfterPreflightCannotSendTheOldCommand() async throws {
    let fixture = SessionFixture()
    let session = fixture.makeSession(apiResponses: [
      .success(try states(active: "off", now: fixture.now), statusCode: 200)
    ])
    let original = fixture.credentials()
    try await session.install(original)
    let context = try await session.requestContext(for: HomeAssistantServerIdentity(original))
    _ = try await session.authenticatedGET(path: "api/states")
    var replacement = original
    replacement.accessToken = "replacement"
    try await session.install(replacement)
    do {
      _ = try await session.authenticatedPOST(
        path: "api/services/sigen_mysigen/start_battery_override", body: Data("{}".utf8),
        expectedContext: context)
      XCTFail("An old preflight must not authorize a replacement session write")
    } catch HomeAssistantAPIError.staleOperation {
      XCTAssertEqual(fixture.apiLoader.requests.map { $0.url?.path }, ["/api/states"])
    }
  }

  func testFailedReplacementBetweenPreflightAndServiceWriteInvalidatesCommand() async throws {
    let fixture = SessionFixture()
    let session = fixture.makeSession(apiResponses: [
      .success(try states(active: "off", now: fixture.now), statusCode: 200),
      .success(Data("invalid".utf8), statusCode: 200),
      .success(Data("invalid".utf8), statusCode: 200),
    ])
    let original = fixture.credentials()
    try await session.install(original)
    let initialEpoch = await session.connectionSnapshot().authenticationSessionEpoch
    let preflight = BatteryPreflightGate(now: fixture.now)
    defer { preflight.release() }
    let client = HomeAssistantAPIClient(session: session, now: preflight.timeAfterPreflight)
    let operation = Task {
      try await client.performBatteryControl(
        .start(mode: .hold, minutes: 60, powerLimit: nil),
        expectedServer: HomeAssistantServerIdentity(original))
    }
    await fulfillment(of: [preflight.completed], timeout: 1)
    var replacement = original
    replacement.accessToken = "replacement"
    do {
      try await session.verifyAndInstall(replacement) { _ in
        throw HomeAssistantAPIError.invalidResponse
      }
      XCTFail("Expected the replacement attempt to fail")
    } catch HomeAssistantAPIError.invalidResponse {
    }
    let currentEpoch = await session.connectionSnapshot().authenticationSessionEpoch
    XCTAssertEqual(currentEpoch, initialEpoch)
    preflight.release()
    do {
      try await operation.value
      XCTFail("Expected the interrupted write to fail")
    } catch HomeAssistantAPIError.staleOperation {
      XCTAssertFalse(fixture.apiLoader.requests.contains { $0.httpMethod == "POST" })
    }
  }

  private func states(active: String, now: Date, mode: String = "unknown", end: Date? = nil) throws
    -> Data
  {
    typealias Snapshot = HomeAssistantBatteryControlSnapshot
    let values = [
      Snapshot.activeEntityID: active, Snapshot.cloudUpdateEntityID: now.ISO8601Format(),
      Snapshot.modeEntityID: mode, Snapshot.endEntityID: end?.ISO8601Format() ?? "unknown",
      Snapshot.autoExportEntityID: "off",
    ]
    return try JSONSerialization.data(
      withJSONObject: values.map { key, value in
        ["entity_id": key, "state": value, "attributes": [:]] as [String: Any]
      })
  }
}

private final class BatteryPreflightGate: @unchecked Sendable {
  let completed = XCTestExpectation(description: "Battery preflight has completed")
  private let semaphore = DispatchSemaphore(value: 0)
  private let now: Date

  init(now: Date) { self.now = now }

  func timeAfterPreflight() -> Date {
    completed.fulfill()
    XCTAssertEqual(semaphore.wait(timeout: .now() + 5), .success)
    return now
  }

  func release() { semaphore.signal() }
}

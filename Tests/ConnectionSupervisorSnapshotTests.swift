import Foundation
import XCTest

@testable import Bruce

final class ConnectionSupervisorSnapshotTests: XCTestCase {
  func testSocketSnapshotPublishesFreshStateWithoutHTTPAndReconcilesBufferedEvents() async throws {
    let fixture = SupervisorFixture(snapshotValues: [])
    try await fixture.install()
    let connection = ScriptedHomeAssistantConnection(
      socketSnapshot: try XCTUnwrap(String(bytes: temperatureStates(value: 21), encoding: .utf8)),
      blocksSocketSnapshot: true
    )
    let supervisor = fixture.makeSupervisor(
      connector: ScriptedHomeAssistantConnector(connections: [connection]))
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())
    await fulfillment(of: [connection.socketSnapshotStarted], timeout: 5)
    connection.yield(stateChangedEvent(entityID: "climate.bedroom", value: 24))
    connection.completeSocketSnapshot()
    await fulfillment(of: [probe.received(at: 0)], timeout: 5)
    let live = try probe.value(at: 0)
    XCTAssertEqual(live.phase, .live)
    XCTAssertEqual(live.states.first?.temperatureReading(unit: "°C", metadata: nil)?.value, 24)
    XCTAssertEqual(connection.socketSnapshotCount, 1)
    XCTAssertTrue(fixture.apiLoader.requests.isEmpty)
    await probe.cancel()
  }

  func testMalformedSocketSnapshotFallsBackToValidatedHTTPOnSameConnection() async throws {
    let fixture = SupervisorFixture(snapshotValues: [21])
    try await fixture.install()
    let connection = ScriptedHomeAssistantConnection(socketSnapshot: "{}")
    let connector = ScriptedHomeAssistantConnector(connections: [connection])
    let supervisor = fixture.makeSupervisor(connector: connector)
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())
    await fulfillment(of: [probe.received(at: 0)], timeout: 5)
    let live = try probe.value(at: 0)
    XCTAssertEqual(live.phase, .live)
    XCTAssertEqual(live.states.first?.temperatureReading(unit: "°C", metadata: nil)?.value, 21)
    XCTAssertEqual(connection.socketSnapshotCount, 1)
    XCTAssertEqual(fixture.apiLoader.requests.count, 1)
    XCTAssertEqual(connector.connectionCount, 1)
    await probe.cancel()
  }

  func testLostSnapshotTransportRetriesSocketSnapshotOnReplacement() async throws {
    let fixture = SupervisorFixture(snapshotValues: [])
    try await fixture.install()
    let first = ScriptedHomeAssistantConnection(blocksSocketSnapshot: true)
    let replacement = ScriptedHomeAssistantConnection(
      socketSnapshot: try XCTUnwrap(String(bytes: temperatureStates(value: 23), encoding: .utf8)))
    let connector = ScriptedHomeAssistantConnector(connections: [first, replacement])
    let supervisor = fixture.makeSupervisor(connector: connector)
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())
    await fulfillment(of: [first.socketSnapshotStarted], timeout: 5)
    first.fail(with: URLError(.networkConnectionLost))
    await fulfillment(of: [first.cancelled, probe.received(at: 1)], timeout: 5)
    XCTAssertEqual(try probe.value(at: 0).phase, .reconnecting)
    let live = try probe.value(at: 1)
    XCTAssertEqual(live.phase, .live)
    XCTAssertEqual(live.states.first?.temperatureReading(unit: "°C", metadata: nil)?.value, 23)
    XCTAssertEqual(first.socketSnapshotCount, 1)
    XCTAssertEqual(replacement.socketSnapshotCount, 1)
    XCTAssertTrue(fixture.apiLoader.requests.isEmpty)
    XCTAssertEqual(connector.connectionCount, 2)
    await probe.cancel()
  }
  func testOversizedSocketSnapshotFallsBackToHTTPOnReplacementTransport() async throws {
    let fixture = SupervisorFixture(snapshotValues: [23])
    try await fixture.install()
    let first = ScriptedHomeAssistantConnection(blocksSocketSnapshot: true)
    let replacement = ScriptedHomeAssistantConnection()
    let connector = ScriptedHomeAssistantConnector(connections: [first, replacement])
    let supervisor = fixture.makeSupervisor(connector: connector)
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())
    await fulfillment(of: [first.socketSnapshotStarted], timeout: 5)
    first.fail(with: URLError(.dataLengthExceedsMaximum))
    await fulfillment(of: [first.cancelled, probe.received(at: 1)], timeout: 5)
    XCTAssertEqual(try probe.value(at: 0).phase, .reconnecting)
    let live = try probe.value(at: 1)
    XCTAssertEqual(live.phase, .live)
    XCTAssertEqual(live.states.first?.temperatureReading(unit: "°C", metadata: nil)?.value, 23)
    XCTAssertEqual(first.socketSnapshotCount, 1)
    XCTAssertEqual(replacement.socketSnapshotCount, 0)
    XCTAssertEqual(fixture.apiLoader.requests.count, 1)
    XCTAssertEqual(connector.connectionCount, 2)
    await probe.cancel()
  }
}

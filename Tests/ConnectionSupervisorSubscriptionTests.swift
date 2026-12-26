import XCTest

@testable import Bruce

final class ConnectionSupervisorSubscriptionTests: XCTestCase {
  func testSubscriptionsArePipelinedBeforeStateSnapshot() async throws {
    let fixture = SupervisorFixture(snapshotValues: [24])
    try await fixture.install()
    let connection = ScriptedHomeAssistantConnection(blocksSubscriptions: true)
    let connector = ScriptedHomeAssistantConnector(connections: [connection])
    let supervisor = fixture.makeSupervisor(connector: connector)
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())
    await fulfillment(of: [connection.subscriptionsSent], timeout: 5)
    XCTAssertTrue(fixture.apiLoader.requests.isEmpty)
    // Responses can arrive out of order. The snapshot must wait for the last one.
    for id in (2...6).reversed() { connection.completeCommand(id: id) }
    connection.completeCommand(id: 1)
    await fulfillment(of: [probe.received(at: 0)], timeout: 5)
    XCTAssertEqual(try probe.value(at: 0).phase, .live)
    XCTAssertEqual(fixture.apiLoader.requests.count, 1)
    await probe.cancel()
  }

  func testAvailableStateDataKeepsUpdatingWhileRejectedMetadataSubscriptionRetries() async throws {
    let fixture = SupervisorFixture(snapshotValues: [24])
    try await fixture.install()
    let connection = ScriptedHomeAssistantConnection(blocksSubscriptions: true)
    let connector = ScriptedHomeAssistantConnector(connections: [connection])
    let clock = ControlledConnectionClock()
    let supervisor = fixture.makeSupervisor(connector: connector, clock: clock.connectionClock)
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())
    await fulfillment(of: [connection.subscriptionsSent], timeout: 5)
    for id in 1...5 { connection.completeCommand(id: id) }
    await fulfillment(of: [probe.received(at: 0)], timeout: 5)
    let partial = try probe.value(at: 0)
    XCTAssertEqual(partial.phase, .synchronizing)
    XCTAssertEqual(partial.states.first?.temperatureReading(unit: "°C", metadata: nil)?.value, 24)

    connection.yield(stateChangedEvent(entityID: "climate.bedroom", value: 25))
    await fulfillment(of: [probe.received(at: 1)], timeout: 5)
    let updated = try probe.value(at: 1)
    XCTAssertEqual(updated.phase, .synchronizing)
    XCTAssertEqual(updated.states.first?.temperatureReading(unit: "°C", metadata: nil)?.value, 25)
    connection.completeCommand(id: 6, success: false)
    await fulfillment(of: [clock.expectSleep(.milliseconds(250))], timeout: 5)
    clock.resume(.milliseconds(250), advancingBy: 0.25)
    await fulfillment(of: [connection.subscriptionSent(at: 7)], timeout: 5)
    XCTAssertEqual(connection.subscriptionTypes.last, "label_registry_updated")
    connection.completeCommand(id: try XCTUnwrap(connection.subscriptionIDs.last))
    await fulfillment(of: [probe.received(at: 2)], timeout: 5)
    let recovered = try probe.value(at: 2)
    XCTAssertEqual(recovered.phase, .live)
    XCTAssertNotEqual(recovered.generation, partial.generation)
    XCTAssertEqual(recovered.states, updated.states)
    XCTAssertEqual(fixture.apiLoader.requests.count, 1)
    XCTAssertEqual(connector.connectionCount, 1)
    XCTAssertEqual(connection.subscriptionCount, 7)
    await probe.cancel()
  }

  func testStateSubscriptionRejectionRetriesWithoutRestartingSuccessfulMetadata() async throws {
    let fixture = SupervisorFixture(snapshotValues: [24])
    try await fixture.install()
    let connection = ScriptedHomeAssistantConnection(blocksSubscriptions: true)
    let connector = ScriptedHomeAssistantConnector(connections: [connection])
    let clock = ControlledConnectionClock()
    let supervisor = fixture.makeSupervisor(connector: connector, clock: clock.connectionClock)
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())
    await fulfillment(of: [connection.subscriptionsSent], timeout: 5)
    for id in 2...6 { connection.completeCommand(id: id) }
    connection.completeCommand(id: 1, success: false)
    await fulfillment(of: [clock.expectSleep(.milliseconds(250))], timeout: 5)
    XCTAssertTrue(fixture.apiLoader.requests.isEmpty)
    clock.resume(.milliseconds(250), advancingBy: 0.25)
    await fulfillment(of: [connection.subscriptionSent(at: 7)], timeout: 5)
    XCTAssertEqual(connection.subscriptionTypes.last, "state_changed")
    connection.completeCommand(id: try XCTUnwrap(connection.subscriptionIDs.last))
    await fulfillment(of: [probe.received(at: 0)], timeout: 5)
    XCTAssertEqual(try probe.value(at: 0).phase, .live)
    XCTAssertEqual(fixture.apiLoader.requests.count, 1)
    XCTAssertEqual(connector.connectionCount, 1)
    await probe.cancel()
  }

  func testSuspensionCancelsPendingMetadataRetry() async throws {
    let fixture = SupervisorFixture(snapshotValues: [24])
    try await fixture.install()
    let connection = ScriptedHomeAssistantConnection(blocksSubscriptions: true)
    let connector = ScriptedHomeAssistantConnector(connections: [connection])
    let clock = ControlledConnectionClock()
    let supervisor = fixture.makeSupervisor(connector: connector, clock: clock.connectionClock)
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())
    await fulfillment(of: [connection.subscriptionsSent], timeout: 5)
    for id in 1...5 { connection.completeCommand(id: id) }
    await fulfillment(of: [probe.received(at: 0)], timeout: 5)
    connection.completeCommand(id: 6, success: false)
    await fulfillment(of: [clock.expectSleep(.milliseconds(250))], timeout: 5)
    await supervisor.setApplicationActive(false)
    await fulfillment(of: [connection.cancelled, probe.received(at: 1)], timeout: 5)
    XCTAssertEqual(try probe.value(at: 1).phase, .reconnecting)
    clock.resume(.milliseconds(250), advancingBy: 0.25)
    await supervisor.stop()
    XCTAssertEqual(connection.subscriptionCount, 6)
    XCTAssertEqual(connector.connectionCount, 1)
    await probe.cancel()
  }

  func testMissingMetadataAcknowledgementReplacesTransportWithoutDuplicatingSubscriptions()
    async throws
  {
    let fixture = SupervisorFixture(snapshotValues: [24, 26])
    try await fixture.install()
    let first = ScriptedHomeAssistantConnection(blocksSubscriptions: true)
    let replacement = ScriptedHomeAssistantConnection(blocksSubscriptions: true)
    let connector = ScriptedHomeAssistantConnector(connections: [first, replacement])
    let clock = ControlledConnectionClock()
    let supervisor = fixture.makeSupervisor(connector: connector, clock: clock.connectionClock)
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())
    await fulfillment(
      of: [first.subscriptionsSent, clock.expectSleep(.seconds(30), count: 6)], timeout: 5)
    for id in (1...5).reversed() { first.completeCommand(id: id) }
    await fulfillment(of: [probe.received(at: 0)], timeout: 5)
    XCTAssertEqual(try probe.value(at: 0).phase, .synchronizing)
    clock.resumeAll(.seconds(30), advancingBy: 30)
    await fulfillment(of: [first.cancelled, replacement.subscriptionsSent], timeout: 5)
    for id in (1...6).reversed() { replacement.completeCommand(id: id) }
    await fulfillment(of: [probe.received(at: 2)], timeout: 5)
    XCTAssertEqual(try probe.value(at: 1).phase, .reconnecting)
    let live = try probe.value(at: 2)
    XCTAssertEqual(live.phase, .live)
    XCTAssertEqual(live.states.first?.temperatureReading(unit: "°C", metadata: nil)?.value, 26)
    XCTAssertEqual(first.subscriptionCount, 6)
    XCTAssertEqual(replacement.subscriptionCount, 6)
    XCTAssertEqual(connector.connectionCount, 2)
    XCTAssertEqual(fixture.apiLoader.requests.count, 2)
    await probe.cancel()
  }

  func testWakeDuringPartialSynchronizationInvalidatesCurrentDataAndReplacesSocket() async throws {
    let fixture = SupervisorFixture(snapshotValues: [21, 23])
    try await fixture.install()
    let first = ScriptedHomeAssistantConnection(blocksSubscriptions: true)
    let replacement = ScriptedHomeAssistantConnection(blocksAuthentication: true)
    let connector = ScriptedHomeAssistantConnector(connections: [first, replacement])
    let supervisor = fixture.makeSupervisor(connector: connector)
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())
    await fulfillment(of: [first.subscriptionsSent], timeout: 5)
    for id in 1...5 { first.completeCommand(id: id) }
    await fulfillment(of: [probe.received(at: 0)], timeout: 5)
    XCTAssertEqual(try probe.value(at: 0).phase, .synchronizing)
    await supervisor.receiveWakeHint()
    await fulfillment(
      of: [probe.received(at: 1), first.cancelled, replacement.authenticationStarted], timeout: 5)
    XCTAssertEqual(try probe.value(at: 1).phase, .reconnecting)
    replacement.completeAuthentication()
    await fulfillment(of: [probe.received(at: 2)], timeout: 5)
    XCTAssertEqual(try probe.value(at: 2).phase, .live)
    XCTAssertEqual(connector.connectionCount, 2)
    await probe.cancel()
  }

}

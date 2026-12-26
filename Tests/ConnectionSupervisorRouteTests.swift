import XCTest

@testable import Bruce

final class ConnectionSupervisorRouteTests: XCTestCase {
  func testTerminalPreferredRouteFailureFallsBackToAlternateRoute() async throws {
    let fixture = SupervisorFixture(snapshotValues: [24], externalURL: homeExternalURL)
    try await fixture.install()
    let rejected = ScriptedHomeAssistantConnection(authenticationResponse: "unexpected")
    let alternate = ScriptedHomeAssistantConnection()
    let connector = ScriptedHomeAssistantConnector(connections: [rejected, alternate])
    let supervisor = fixture.makeSupervisor(connector: connector)
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())

    await fulfillment(of: [probe.received(at: 0)], timeout: 5)
    let recovered = try probe.value(at: 0)
    await probe.cancel()

    XCTAssertEqual(recovered.phase, .live)
    XCTAssertEqual(recovered.states.first?.state, "cool")
    XCTAssertEqual(connector.connectedURLs.map(\.absoluteString), expectedURLs)
  }

  func testTerminalFailureAfterEveryRoutePublishesUnavailableWithoutLooping() async throws {
    let fixture = SupervisorFixture(snapshotValues: [], externalURL: homeExternalURL)
    try await fixture.install()
    let preferred = ScriptedHomeAssistantConnection(authenticationResponse: "unexpected")
    let alternate = ScriptedHomeAssistantConnection(authenticationResponse: "unexpected")
    let connector = ScriptedHomeAssistantConnector(connections: [preferred, alternate])
    let supervisor = fixture.makeSupervisor(connector: connector)
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())

    await fulfillment(of: [probe.received(at: 0)], timeout: 5)
    let unavailable = try probe.value(at: 0)
    let state = await supervisor.state
    await probe.cancel()

    XCTAssertEqual(unavailable.phase, .unavailable)
    XCTAssertEqual(state, .requiresUserAction)
    XCTAssertEqual(connector.connectionCount, 2)
    XCTAssertEqual(connector.connectedURLs.map(\.absoluteString), expectedURLs)
  }

  func testForegroundRacesBothRoutesWhenSwitchingNetworksInEitherDirection() async throws {
    let fixture = SupervisorFixture(snapshotValues: [21, 22, 23], externalURL: homeExternalURL)
    try await fixture.install()
    let connections = (0..<6).map { _ in
      ScriptedHomeAssistantConnection(blocksAuthentication: true, blocksSubscriptions: true)
    }
    let connector = ScriptedHomeAssistantConnector(connections: connections)
    let clock = ControlledConnectionClock()
    let supervisor = fixture.makeSupervisor(connector: connector, clock: clock.connectionClock)
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())

    for (index, winnerIndex) in [0, 3, 5].enumerated() {
      if index > 0 {
        await supervisor.setApplicationActive(false)
        await fulfillment(of: [probe.received(at: index * 2 - 1)], timeout: 5)
        await supervisor.setApplicationActive(true)
      }
      let startedAt = clock.connectionClock.now()
      let pair = Array(connections[(index * 2)..<(index * 2 + 2)])
      await completeRouteRace(pair, winner: connections[winnerIndex], clock: clock)
      await fulfillment(of: [probe.received(at: index * 2)], timeout: 5)
      XCTAssertEqual(try probe.value(at: index * 2).phase, .live)
      let elapsed = clock.connectionClock.now() - startedAt
      XCTAssertEqual(elapsed, 2)
      if index > 0 {
        // The former serial route selection waited at least 30 seconds on this blocked route.
        XCTAssertLessThanOrEqual(elapsed, 30 * 0.25)
      }
    }
    await probe.cancel()

    XCTAssertEqual(
      connector.connectedURLs.map(\.absoluteString),
      expectedURLs + expectedURLs + Array(expectedURLs.reversed()))
    XCTAssertEqual(
      fixture.apiLoader.requests.compactMap { $0.url?.host },
      ["home.local", "home.example", "home.local"])
    XCTAssertTrue(fixture.authenticationLoader.requests.isEmpty)
  }

  func testAuthenticationRejectionOnLosingRouteDoesNotRefreshCredentials() async throws {
    let fixture = SupervisorFixture(snapshotValues: [24], externalURL: homeExternalURL)
    try await fixture.install()
    let rejected = ScriptedHomeAssistantConnection(authenticationResponse: "auth_invalid")
    let alternate = ScriptedHomeAssistantConnection(blocksAuthentication: true)
    let connector = ScriptedHomeAssistantConnector(connections: [rejected, alternate])
    let supervisor = fixture.makeSupervisor(connector: connector)
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())
    await fulfillment(of: [rejected.cancelled, alternate.authenticationStarted], timeout: 5)
    alternate.completeAuthentication()
    await fulfillment(of: [probe.received(at: 0)], timeout: 5)
    XCTAssertEqual(try probe.value(at: 0).phase, .live)
    XCTAssertTrue(fixture.authenticationLoader.requests.isEmpty)
    await probe.cancel()
  }

  func testSuspensionDuringRouteRaceCancelsBothCandidates() async throws {
    let fixture = SupervisorFixture(snapshotValues: [], externalURL: homeExternalURL)
    try await fixture.install()
    let preferred = ScriptedHomeAssistantConnection(blocksAuthentication: true)
    let alternate = ScriptedHomeAssistantConnection(blocksAuthentication: true)
    let connector = ScriptedHomeAssistantConnector(connections: [preferred, alternate])
    let supervisor = fixture.makeSupervisor(connector: connector)
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())
    await fulfillment(
      of: [preferred.authenticationStarted, alternate.authenticationStarted], timeout: 5)
    await supervisor.setApplicationActive(false)
    await fulfillment(of: [preferred.cancelled, alternate.cancelled], timeout: 5)
    XCTAssertEqual(preferred.subscriptionCount, 0)
    XCTAssertEqual(alternate.subscriptionCount, 0)
    XCTAssertTrue(fixture.apiLoader.requests.isEmpty)
    await probe.cancel()
  }

  func testSubscriptionsArePipelinedAndSnapshotWaitsForEveryAcknowledgement() async throws {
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

  func testRejectedFinalSubscriptionPreventsSnapshotAndLiveReadiness() async throws {
    let fixture = SupervisorFixture(snapshotValues: [])
    try await fixture.install()
    let connection = ScriptedHomeAssistantConnection(blocksSubscriptions: true)
    let supervisor = fixture.makeSupervisor(
      connector: ScriptedHomeAssistantConnector(connections: [connection]))
    let probe = AsyncThrowingStreamTestProbe(await supervisor.stateUpdates())
    await fulfillment(of: [connection.subscriptionsSent], timeout: 5)
    for id in 1...5 { connection.completeCommand(id: id) }
    connection.completeCommand(id: 6, success: false)
    await fulfillment(of: [probe.received(at: 0)], timeout: 5)
    XCTAssertEqual(try probe.value(at: 0).phase, .unavailable)
    XCTAssertTrue(fixture.apiLoader.requests.isEmpty)
    await probe.cancel()
  }

  private func completeRouteRace(
    _ pair: [ScriptedHomeAssistantConnection],
    winner: ScriptedHomeAssistantConnection,
    clock: ControlledConnectionClock
  ) async {
    await fulfillment(of: pair.map(\.authenticationStarted), timeout: 5)
    clock.advance(by: 1)
    winner.completeAuthentication()
    await fulfillment(of: [winner.subscriptionsSent], timeout: 5)
    clock.advance(by: 1)
    for id in 1...6 { winner.completeCommand(id: id) }
    XCTAssertEqual(winner.subscriptionCount, 6)
    for loser in pair where loser !== winner {
      XCTAssertTrue(loser.isCancelled)
      XCTAssertEqual(loser.subscriptionCount, 0)
    }
  }

  private var homeExternalURL: URL? { URL(string: "https://home.example") }
  private var expectedURLs: [String] {
    ["ws://home.local:8123/api/websocket", "wss://home.example/api/websocket"]
  }
}

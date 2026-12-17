import XCTest

@testable import Bruce

@MainActor
final class VoiceSocketHeartbeatTests: XCTestCase {
  func testMissingPongDisconnectsBeforeSendingAnotherPing() async {
    let clock = ControlledConnectionClock()
    let heartbeat = makeHeartbeat(clock)
    let disconnected = expectation(description: "Missing pong disconnects the socket")
    var pingCount = 0
    heartbeat.start(sendPing: { _ in pingCount += 1 }, onDisconnect: { disconnected.fulfill() })

    await tick(clock)
    await tick(clock)
    await fulfillment(of: [disconnected], timeout: 2)
    XCTAssertEqual(pingCount, 1)
  }

  func testPongAllowsTheNextHeartbeat() async {
    let clock = ControlledConnectionClock()
    let heartbeat = makeHeartbeat(clock)
    let sent = expectation(description: "Both pings were sent")
    sent.expectedFulfillmentCount = 2
    heartbeat.start(
      sendPing: { pong in
        pong(true)
        sent.fulfill()
      },
      onDisconnect: { XCTFail("A successful pong keeps the socket connected") })

    await tick(clock)
    await tick(clock)
    await fulfillment(of: [sent], timeout: 2)
    heartbeat.stop()
  }

  func testStoppingAndReplacingTheHeartbeatIgnoresTheOldPong() async throws {
    let clock = ControlledConnectionClock()
    let heartbeat = makeHeartbeat(clock)
    let initialPing = expectation(description: "Initial ping is outstanding")
    var oldPong: VoiceSocketHeartbeat.Pong?
    heartbeat.start(
      sendPing: {
        oldPong = $0
        initialPing.fulfill()
      },
      onDisconnect: { XCTFail("The closed socket must ignore a late pong failure") })
    await tick(clock)
    await fulfillment(of: [initialPing], timeout: 2)
    heartbeat.stop()

    let replacementPing = expectation(description: "Replacement sends its own ping")
    heartbeat.start(
      sendPing: { pong in
        pong(true)
        replacementPing.fulfill()
      },
      onDisconnect: { XCTFail("The replacement socket must ignore an earlier ping failure") })
    try XCTUnwrap(oldPong)(false)
    await tick(clock)
    await fulfillment(of: [replacementPing], timeout: 2)
    heartbeat.stop()
  }

  private func makeHeartbeat(_ clock: ControlledConnectionClock) -> VoiceSocketHeartbeat {
    VoiceSocketHeartbeat { try await clock.connectionClock.sleep(.seconds(15), nil) }
  }

  private func tick(_ clock: ControlledConnectionClock) async {
    await fulfillment(of: [clock.expectSleep(.seconds(15))], timeout: 2)
    clock.resume(.seconds(15), advancingBy: 15)
  }
}

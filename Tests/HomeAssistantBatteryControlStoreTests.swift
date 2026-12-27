import Combine
import XCTest

@testable import Bruce

@MainActor
final class HomeAssistantBatteryControlStoreTests: XCTestCase {
  private typealias Snapshot = HomeAssistantBatteryControlSnapshot
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  func testSubmissionWaitsForLiveConfirmation() async throws {
    let source = ControlledStateSource()
    let controller = BatteryControllerStub()
    let timeout = ControlledHomeEnergyDelay(delayCount: 1)
    let store = HomeAssistantBatteryControlStore(
      states: source, controller: controller, now: { [now] in now },
      confirmationSleep: timeout.sleep)
    let observation = Task { await store.observeUpdates() }
    defer { observation.cancel() }
    await fulfillment(of: [source.started], timeout: 1)
    source.yield(.live(try states(active: "off")))
    await waitForValue(store.$isLive, matching: true)
    let command = HomeAssistantBatteryControlCommand.start(
      mode: .hold, minutes: 60, powerLimit: nil)
    store.send(command)
    await fulfillment(of: [controller.called, timeout.started(at: 0)], timeout: 1)
    XCTAssertEqual(store.pending, command)
    XCTAssertEqual(store.snapshot.overrideState, .inactive)
    source.yield(
      .live(try states(active: "on", mode: "hold_battery", end: now.addingTimeInterval(3600))))
    await waitForValue(store.$pending, matching: nil)
    XCTAssertFalse(store.overrideChangeUnconfirmed)
    XCTAssertEqual(
      store.snapshot.overrideState,
      .active(.init(mode: .hold, endsAt: now.addingTimeInterval(3600), source: nil)))
    await fulfillment(of: [timeout.completed(at: 0)], timeout: 1)
    observation.cancel()
    await fulfillment(of: [source.cancelled], timeout: 1)
    await observation.value
  }

  func testFailedCommandShowsUnconfirmedWithoutInventingAnOverride() async throws {
    let source = ControlledStateSource()
    let controller = BatteryControllerStub(fails: true)
    let store = HomeAssistantBatteryControlStore(
      states: source, controller: controller, now: { [now] in now })
    let observation = Task { await store.observeUpdates() }
    defer { observation.cancel() }
    await fulfillment(of: [source.started], timeout: 1)
    source.yield(.live(try states(active: "off")))
    await waitForValue(store.$isLive, matching: true)
    let command = HomeAssistantBatteryControlCommand.start(
      mode: .hold, minutes: 60, powerLimit: nil)
    store.send(command)
    await waitForValue(store.$overrideChangeUnconfirmed, matching: true)
    XCTAssertEqual(store.snapshot.overrideState, .inactive)
    XCTAssertNil(store.pending)
    XCTAssertFalse(store.canSend(command, at: now))
  }

  func testReconnectRetainsStatusAndDisablesWrites() async throws {
    let source = ControlledStateSource()
    let store = HomeAssistantBatteryControlStore(
      states: source, controller: BatteryControllerStub(), now: { [now] in now })
    let observation = Task { await store.observeUpdates() }
    defer { observation.cancel() }
    await fulfillment(of: [source.started], timeout: 1)
    let states = try states(active: "off")
    source.yield(.live(states))
    await waitForValue(store.$isLive, matching: true)
    source.yield(.reconnecting(states))
    await waitForValue(store.$isLive, matching: false)
    XCTAssertEqual(store.snapshot.overrideState, .inactive)
    XCTAssertFalse(store.canSend(.start(mode: .hold, minutes: 60, powerLimit: nil), at: now))
    XCTAssertFalse(store.canSend(.setAutoExport(true), at: now))
  }

  func testUnconfirmedSuccessfulRequestTimesOut() async throws {
    let source = ControlledStateSource()
    let timeout = ControlledHomeEnergyDelay(delayCount: 1)
    let store = HomeAssistantBatteryControlStore(
      states: source, controller: BatteryControllerStub(), now: { [now] in now },
      confirmationSleep: timeout.sleep)
    let observation = Task { await store.observeUpdates() }
    defer { observation.cancel() }
    await fulfillment(of: [source.started], timeout: 1)
    source.yield(.live(try states(active: "off")))
    await waitForValue(store.$isLive, matching: true)
    let command = HomeAssistantBatteryControlCommand.start(
      mode: .hold, minutes: 60, powerLimit: nil)
    XCTAssertTrue(store.send(command))
    await fulfillment(of: [timeout.started(at: 0)], timeout: 1)
    timeout.finish(0)
    await waitForValue(store.$overrideChangeUnconfirmed, matching: true)
    XCTAssertNil(store.pending)
    XCTAssertEqual(store.snapshot.overrideState, .inactive)
    XCTAssertFalse(store.send(command))
  }

  func testSuspensionInvalidatesPendingWriteAndBlocksFurtherWrites() async throws {
    let source = ControlledStateSource()
    let gate = ControlledHomeEnergyDelay(delayCount: 1)
    let store = HomeAssistantBatteryControlStore(
      states: source, controller: DeferredBatteryController(gate: gate), now: { [now] in now })
    let observation = Task { await store.observeUpdates() }
    defer {
      observation.cancel()
      gate.finish(0)
    }
    await fulfillment(of: [source.started], timeout: 1)
    source.yield(.live(try states(active: "off")))
    await waitForValue(store.$isLive, matching: true)
    let command = HomeAssistantBatteryControlCommand.start(
      mode: .hold, minutes: 60, powerLimit: nil)
    XCTAssertTrue(store.send(command))
    await fulfillment(of: [gate.started(at: 0)], timeout: 1)
    store.suspend()
    XCTAssertFalse(store.isLive)
    XCTAssertNil(store.pending)
    XCTAssertTrue(store.overrideChangeUnconfirmed)
    XCTAssertFalse(store.send(command))
    gate.finish(0)
    await fulfillment(of: [gate.completed(at: 0)], timeout: 1)
    XCTAssertNil(store.pending)
    XCTAssertEqual(store.snapshot.overrideState, .inactive)
  }

  func testLateCompletionCannotClearNewerOperationAfterAccessReplacement() async throws {
    let source = ControlledStateSource()
    let gate = ControlledHomeEnergyDelay(delayCount: 2)
    let store = HomeAssistantBatteryControlStore(
      states: source, controller: DeferredBatteryController(gate: gate), now: { [now] in now })
    let oldObservation = Task { await store.observeUpdates() }
    defer {
      oldObservation.cancel()
      gate.finish(0)
      gate.finish(1)
    }
    await fulfillment(of: [source.started], timeout: 1)
    source.yield(.live(try states(active: "off")))
    await waitForValue(store.$isLive, matching: true)
    let first = HomeAssistantBatteryControlCommand.start(mode: .hold, minutes: 60, powerLimit: nil)
    XCTAssertTrue(store.send(first))
    await fulfillment(of: [gate.started(at: 0)], timeout: 1)
    await store.synchronize(with: .signedOut)
    oldObservation.cancel()
    await oldObservation.value
    let subscribed = source.expectSubscriptionCount(2)
    let newObservation = Task { await store.observeUpdates() }
    defer { newObservation.cancel() }
    await fulfillment(of: [subscribed], timeout: 1)
    source.yield(.live(try states(active: "off")))
    await waitForValue(store.$isLive, matching: true)
    let second = HomeAssistantBatteryControlCommand.setAutoExport(true)
    XCTAssertTrue(store.send(second))
    await fulfillment(of: [gate.started(at: 1)], timeout: 1)
    gate.finish(0)
    await fulfillment(of: [gate.completed(at: 0)], timeout: 1)
    XCTAssertEqual(store.pending, second)
    XCTAssertFalse(store.overrideChangeUnconfirmed)
  }

  func testAutoExportIsOptimisticAndRollsBackIndependentlyOnTimeout() async throws {
    let source = ControlledStateSource()
    let timeout = ControlledHomeEnergyDelay(delayCount: 1)
    let store = HomeAssistantBatteryControlStore(
      states: source, controller: BatteryControllerStub(), now: { [now] in now },
      confirmationSleep: timeout.sleep)
    let observation = Task { await store.observeUpdates() }
    defer { observation.cancel() }
    await fulfillment(of: [source.started], timeout: 1)
    source.yield(.live(try states(active: "off")))
    await waitForValue(store.$isLive, matching: true)
    XCTAssertTrue(store.send(.setAutoExport(true)))
    XCTAssertEqual(store.displayedAutoExport, true)
    XCTAssertEqual(store.snapshot.autoExport, .disabled)
    await fulfillment(of: [timeout.started(at: 0)], timeout: 1)
    timeout.finish(0)
    await waitForValue(store.$autoExportChangeUnconfirmed, matching: true)
    XCTAssertEqual(store.displayedAutoExport, false)
    XCTAssertFalse(store.overrideChangeUnconfirmed)
  }

  func testUnconfirmedOverrideDoesNotPreventOrGetClearedByAutoExportChange() async throws {
    let source = ControlledStateSource()
    let timeout = ControlledHomeEnergyDelay(delayCount: 2)
    let gate = ControlledHomeEnergyDelay(delayCount: 2)
    let store = HomeAssistantBatteryControlStore(
      states: source, controller: DeferredBatteryController(gate: gate), now: { [now] in now },
      confirmationSleep: timeout.sleep)
    let observation = Task { await store.observeUpdates() }
    defer {
      observation.cancel()
      gate.finish(0)
      gate.finish(1)
      timeout.finish(0)
      timeout.finish(1)
    }
    await fulfillment(of: [source.started], timeout: 1)
    source.yield(.live(try states(active: "off")))
    await waitForValue(store.$isLive, matching: true)
    let command = HomeAssistantBatteryControlCommand.start(
      mode: .hold, minutes: 60, powerLimit: nil)
    XCTAssertTrue(store.send(command))
    await fulfillment(of: [gate.started(at: 0)], timeout: 1)
    gate.finish(0)
    await fulfillment(of: [timeout.started(at: 0)], timeout: 1)
    timeout.finish(0)
    await waitForValue(store.$overrideChangeUnconfirmed, matching: true)
    XCTAssertFalse(store.canSend(command, at: now))
    XCTAssertTrue(store.send(.setAutoExport(true)))
    XCTAssertEqual(store.displayedAutoExport, true)
    await fulfillment(of: [gate.started(at: 1)], timeout: 1)
    gate.finish(1)
    await fulfillment(of: [timeout.started(at: 1)], timeout: 1)
    source.yield(.live(try states(active: "off", autoExport: "on")))
    await waitForValue(store.$pending, matching: nil)
    XCTAssertEqual(store.displayedAutoExport, true)
    XCTAssertFalse(store.autoExportChangeUnconfirmed)
    XCTAssertTrue(store.overrideChangeUnconfirmed)
    XCTAssertFalse(store.canSend(command, at: now))
  }

  private func states(
    active: String, mode: String = "unknown", end: Date? = nil, autoExport: String = "off"
  ) throws
    -> [HomeAssistantState]
  {
    let values = [
      Snapshot.activeEntityID: active, Snapshot.modeEntityID: mode,
      Snapshot.endEntityID: end?.ISO8601Format() ?? "unknown",
      Snapshot.cloudUpdateEntityID: now.ISO8601Format(), Snapshot.autoExportEntityID: autoExport,
    ]
    let data = try JSONSerialization.data(
      withJSONObject: values.map { key, value in
        ["entity_id": key, "state": value, "attributes": [:]] as [String: Any]
      })
    return try JSONDecoder().decode([HomeAssistantState].self, from: data)
  }

  private func waitForValue<P: Publisher>(_ publisher: P, matching expected: P.Output) async
  where P.Output: Equatable, P.Failure == Never {
    let published = expectation(description: "Expected value published")
    let subscription = publisher.filter { $0 == expected }.prefix(1).sink { _ in published.fulfill()
    }
    await fulfillment(of: [published], timeout: 1)
    withExtendedLifetime(subscription) {}
  }
}

private final class BatteryControllerStub: HomeAssistantBatteryControlControlling,
  @unchecked Sendable
{
  let called = XCTestExpectation(description: "Battery command submitted")
  private let fails: Bool

  init(fails: Bool = false) { self.fails = fails }

  func performBatteryControl(
    _ command: HomeAssistantBatteryControlCommand, expectedServer: HomeAssistantServerIdentity?
  ) async throws {
    called.fulfill()
    if fails { throw HomeAssistantAPIError.invalidResponse }
  }
}

private struct DeferredBatteryController: HomeAssistantBatteryControlControlling {
  let gate: ControlledHomeEnergyDelay

  func performBatteryControl(
    _ command: HomeAssistantBatteryControlCommand, expectedServer: HomeAssistantServerIdentity?
  ) async throws {
    // Simulate transport work that continues after its caller has been cancelled.
    let request = Task { try await gate.sleep(.zero) }
    try await request.value
  }
}

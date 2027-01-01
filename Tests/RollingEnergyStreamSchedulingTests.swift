import XCTest

@testable import Bruce

final class RollingEnergyStreamSchedulingTests: XCTestCase {
  func testRollingDeadlineRefreshesWithoutAnotherStateUpdate() async throws {
    let timestamp = Date(timeIntervalSince1970: 10_000)
    let clock = SchedulingRollingEnergyClock(timestamp)
    let delay = ControlledHomeEnergyDelay(delayCount: 2)
    let loader = SequencedSchedulingRollingTotalsLoader(
      results: [
        .success(
          totals(
            importCost: 0.20,
            earnings: 0.91,
            end: timestamp.addingTimeInterval(10)
          )
        ),
        .success(
          totals(
            importCost: 0.01,
            earnings: 0.02,
            end: timestamp.addingTimeInterval(24 * 60 * 60)
          )
        ),
      ]
    )
    let (source, probe) = makeStream(
      loader: loader,
      clock: clock,
      delay: delay
    )
    await fulfillment(of: [source.started], timeout: 1)
    source.yield(.live(try states()))
    await completeRequest(at: 0, loader: loader, probe: probe, delay: delay)

    clock.advance(by: 10)
    delay.finish(0)
    await completeRequest(at: 1, loader: loader, probe: probe, delay: delay)
    let refreshed = try liveSnapshot(probe.value(at: 3))

    XCTAssertEqual(loader.requestCount, 2)
    XCTAssertEqual(refreshed.importCostLast24HoursDollars, 0.01)
    XCTAssertEqual(refreshed.feedInEarningsLast24HoursDollars, 0.02)
    await probe.cancel()
  }

  func testFailedRequestRetriesWithoutAnotherStateUpdate() async throws {
    let timestamp = Date(timeIntervalSince1970: 10_000)
    let clock = SchedulingRollingEnergyClock(timestamp)
    let delay = ControlledHomeEnergyDelay(delayCount: 2)
    let loader = SequencedSchedulingRollingTotalsLoader(
      results: [
        .failure(URLError(.timedOut)),
        .success(
          totals(
            importCost: 0.20,
            earnings: 0.91,
            end: timestamp.addingTimeInterval(24 * 60 * 60)
          )
        ),
      ]
    )
    let (source, probe) = makeStream(
      loader: loader,
      clock: clock,
      delay: delay
    )
    await fulfillment(of: [source.started], timeout: 1)
    source.yield(.live(try states()))
    await completeRequest(at: 0, loader: loader, probe: probe, delay: delay)
    let failed = try liveSnapshot(probe.value(at: 1))
    XCTAssertEqual(failed.importCostLast24HoursStatus, .failed)

    clock.advanceToRetry()
    delay.finish(0)
    await completeRequest(at: 1, loader: loader, probe: probe, delay: delay)
    let recovered = try liveSnapshot(probe.value(at: 3))

    XCTAssertEqual(loader.requestCount, 2)
    XCTAssertEqual(recovered.importCostLast24HoursStatus, .current)
    XCTAssertEqual(recovered.importCostLast24HoursDollars, 0.20)
    await probe.cancel()
  }

  func testComplementaryPartialResultsKeepOmittedMetricStaleAndRetrying()
    async throws
  {
    let timestamp = Date(timeIntervalSince1970: 10_000)
    let clock = SchedulingRollingEnergyClock(timestamp)
    let delay = ControlledHomeEnergyDelay(delayCount: 2)
    let intervalEnd = timestamp.addingTimeInterval(24 * 60 * 60)
    let loader = SequencedSchedulingRollingTotalsLoader(
      results: [
        .success(
          totals(
            importCost: 0.20,
            earnings: nil,
            end: intervalEnd
          )
        ),
        .success(
          totals(
            importCost: nil,
            earnings: 0.91,
            end: intervalEnd
          )
        ),
      ]
    )
    let (source, probe) = makeStream(
      loader: loader,
      clock: clock,
      delay: delay
    )
    await fulfillment(of: [source.started], timeout: 1)
    source.yield(.live(try states()))
    await completeRequest(at: 0, loader: loader, probe: probe, delay: delay)
    let partial = try liveSnapshot(probe.value(at: 1))
    assertInitialPartialTotals(partial)

    clock.advanceToRetry()
    delay.finish(0)
    await completeRequest(at: 1, loader: loader, probe: probe, delay: delay)
    let complete = try liveSnapshot(probe.value(at: 3))

    XCTAssertEqual(loader.requestCount, 2)
    assertComplementaryPartialTotals(complete)
    assertSecondPartialRetryDeadline(clock.deadline(at: 1), startingAt: timestamp)
    await probe.cancel()
  }

  private func completeRequest(
    at index: Int,
    loader: SequencedSchedulingRollingTotalsLoader,
    probe: AsyncThrowingStreamTestProbe<HomeAssistantLiveUpdate<HomeAssistantHomeEnergySnapshot>>,
    delay: ControlledHomeEnergyDelay
  ) async {
    await fulfillment(of: [loader.started(at: index), probe.received(at: index * 2)], timeout: 5)
    loader.complete(at: index)
    await fulfillment(
      of: [probe.received(at: index * 2 + 1), delay.started(at: index)],
      timeout: 5
    )
  }

  private func makeStream(
    loader: SequencedSchedulingRollingTotalsLoader,
    clock: SchedulingRollingEnergyClock,
    delay: ControlledHomeEnergyDelay
  ) -> (
    ControlledStateSource,
    AsyncThrowingStreamTestProbe<
      HomeAssistantLiveUpdate<HomeAssistantHomeEnergySnapshot>
    >
  ) {
    let source = ControlledStateSource()
    let stream = HomeAssistantHomeEnergyStream(
      states: HomeAssistantStateHub(source: source),
      loader: SchedulingUnusedHomeEnergyLoader(),
      rollingTotalsLoader: loader,
      now: { clock.now },
      rollingRefreshSleep: { deadline in
        clock.record(deadline: deadline)
        try await delay.sleep(.zero)
      }
    )
    return (source, AsyncThrowingStreamTestProbe(stream.homeEnergyUpdates()))
  }

  private func states() throws -> [HomeAssistantState] {
    try JSONDecoder().decode(
      [HomeAssistantState].self,
      from: Data(
        """
        [
          {
            "entity_id":"\(HomeAssistantHomeEnergySnapshot.pvPowerEntityID)",
            "state":"8.4",
            "attributes":{}
          }
        ]
        """.utf8
      )
    )
  }

  private func totals(
    importCost: Double?,
    earnings: Double?,
    end: Date
  ) -> HomeAssistantRollingEnergyTotals {
    HomeAssistantRollingEnergyTotals(
      importCostDollars: importCost,
      feedInEarningsDollars: earnings,
      refreshAfter: end
    )
  }

  private func liveSnapshot(
    _ update: HomeAssistantLiveUpdate<HomeAssistantHomeEnergySnapshot>?
  ) throws -> HomeAssistantHomeEnergySnapshot {
    guard case .live(let snapshot) = try XCTUnwrap(update) else {
      throw HomeAssistantAPIError.invalidResponse
    }
    return snapshot
  }
}

extension RollingEnergyStreamSchedulingTests {
  func testRepeatedFailuresDoNotIncreaseNormalRefreshCadence() async throws {
    let timestamp = Date(timeIntervalSince1970: 10_000)
    let clock = SchedulingRollingEnergyClock(timestamp)
    let delay = ControlledHomeEnergyDelay(delayCount: 3)
    let loader = SequencedSchedulingRollingTotalsLoader(
      results: [
        .failure(URLError(.timedOut)),
        .failure(URLError(.timedOut)),
        .failure(URLError(.timedOut)),
      ]
    )
    let (source, probe) = makeStream(loader: loader, clock: clock, delay: delay)
    await fulfillment(of: [source.started], timeout: 1)
    source.yield(.live(try states()))
    await completeRequest(at: 0, loader: loader, probe: probe, delay: delay)

    clock.advanceToRetry()
    delay.finish(0)
    await completeRequest(at: 1, loader: loader, probe: probe, delay: delay)
    clock.advanceToRetry()
    delay.finish(1)
    await completeRequest(at: 2, loader: loader, probe: probe, delay: delay)

    XCTAssertEqual(loader.requestCount, 3)
    XCTAssertEqual(
      clock.deadline(at: 0),
      timestamp.addingTimeInterval(HomeAssistantRollingEnergyRefreshState.failureRetryInterval)
    )
    XCTAssertEqual(
      clock.deadline(at: 1),
      timestamp.addingTimeInterval(2 * HomeAssistantRollingEnergyRefreshState.failureRetryInterval)
    )
    XCTAssertEqual(
      clock.deadline(at: 2),
      timestamp.addingTimeInterval(3 * HomeAssistantRollingEnergyRefreshState.failureRetryInterval)
    )
    await probe.cancel()
  }

  func testFailedDeadlineRefreshSchedulesOnlyTheFutureRetry() async throws {
    let timestamp = Date(timeIntervalSince1970: 10_000)
    let clock = SchedulingRollingEnergyClock(timestamp)
    let delay = ControlledHomeEnergyDelay(delayCount: 2)
    let loader = SequencedSchedulingRollingTotalsLoader(
      results: [
        .success(
          totals(
            importCost: 0.20,
            earnings: 0.91,
            end: timestamp.addingTimeInterval(10)
          )
        ),
        .failure(URLError(.timedOut)),
      ]
    )
    let (source, probe) = makeStream(loader: loader, clock: clock, delay: delay)
    await fulfillment(of: [source.started], timeout: 1)
    source.yield(.live(try states()))
    await completeRequest(at: 0, loader: loader, probe: probe, delay: delay)

    clock.advance(by: 10)
    delay.finish(0)
    await completeRequest(at: 1, loader: loader, probe: probe, delay: delay)

    XCTAssertEqual(loader.requestCount, 2)
    XCTAssertEqual(
      clock.deadline(at: 1),
      timestamp.addingTimeInterval(
        10 + HomeAssistantRollingEnergyRefreshState.failureRetryInterval
      )
    )
    await probe.cancel()
  }

}

private final class SchedulingRollingEnergyClock: @unchecked Sendable {
  private let lock = NSLock()
  private var storedNow: Date
  private var deadlines: [Date] = []

  init(_ now: Date) {
    storedNow = now
  }

  var now: Date {
    lock.withLock { storedNow }
  }

  func advance(by interval: TimeInterval) {
    lock.withLock {
      storedNow = storedNow.addingTimeInterval(interval)
    }
  }

  func advanceToRetry() {
    advance(by: HomeAssistantRollingEnergyRefreshState.failureRetryInterval)
  }

  func record(deadline: Date) {
    lock.withLock {
      deadlines.append(deadline)
    }
  }

  func deadline(at index: Int) -> Date? {
    lock.withLock {
      deadlines.indices.contains(index) ? deadlines[index] : nil
    }
  }
}

private final class SequencedSchedulingRollingTotalsLoader:
  HomeAssistantRollingEnergyTotalsLoading, @unchecked Sendable
{
  private let lock = NSLock()
  private let results: [Result<HomeAssistantRollingEnergyTotals, any Error>]
  private let responseDelay: ControlledHomeEnergyDelay
  private var storedRequestCount = 0

  init(results: [Result<HomeAssistantRollingEnergyTotals, any Error>]) {
    self.results = results
    responseDelay = ControlledHomeEnergyDelay(delayCount: results.count)
  }

  var requestCount: Int {
    lock.withLock { storedRequestCount }
  }

  func started(at index: Int) -> XCTestExpectation {
    responseDelay.started(at: index)
  }

  func complete(at index: Int) {
    responseDelay.finish(index)
  }

  func loadRollingEnergyTotals() async throws -> HomeAssistantRollingEnergyTotals {
    let index = lock.withLock {
      defer { storedRequestCount += 1 }
      return storedRequestCount
    }
    try await responseDelay.sleep(.zero)
    return try results[index].get()
  }
}

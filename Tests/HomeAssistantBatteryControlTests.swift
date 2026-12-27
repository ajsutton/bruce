import XCTest

@testable import Bruce

final class HomeAssistantBatteryControlTests: XCTestCase {
  private typealias Snapshot = HomeAssistantBatteryControlSnapshot
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  func testInactiveOverrideAndAutoExportAreIndependentlyAvailable() throws {
    let snapshot = try makeSnapshot(active: "off", autoExport: "on")
    XCTAssertEqual(snapshot.overrideState, .inactive)
    XCTAssertEqual(snapshot.autoExport, .enabled)
    XCTAssertTrue(snapshot.hasFreshOverride(at: now))
  }

  func testEVSourceRequiresConfirmedMatchingOverride() throws {
    let end = now.addingTimeInterval(3600)
    let active = try makeSnapshot(
      active: "on", mode: .selfConsumption, end: end,
      extra: [Snapshot.evPhaseEntityID: "Active", Snapshot.evEndEntityID: end.ISO8601Format()]
    )
    XCTAssertEqual(
      active.overrideState,
      .active(.init(mode: .selfConsumption, endsAt: end, source: .overnightEVCharging)))
    let released = try makeSnapshot(
      active: "on", mode: .selfConsumption, end: end,
      extra: [Snapshot.evPhaseEntityID: "Released", Snapshot.evEndEntityID: end.ISO8601Format()]
    )
    XCTAssertEqual(
      released.overrideState, .active(.init(mode: .selfConsumption, endsAt: end, source: nil)))
  }

  func testEVSourceParsesTheBrisbaneOwnershipTimestamp() throws {
    let end = now.addingTimeInterval(3600)
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    formatter.timeZone = TimeZone(secondsFromGMT: 10 * 3600)
    let snapshot = try makeSnapshot(
      active: "on", mode: .selfConsumption, end: end,
      extra: [
        Snapshot.evPhaseEntityID: "Active", Snapshot.evEndEntityID: formatter.string(from: end),
      ])
    XCTAssertEqual(
      snapshot.overrideState,
      .active(.init(mode: .selfConsumption, endsAt: end, source: .overnightEVCharging)))
  }

  func testAmberSourceRequiresExactConfirmedEndAndDischargeMode() throws {
    let end = now.addingTimeInterval(3600)
    let record = "{\"phase\":\"owned\",\"end\":\(end.timeIntervalSince1970)}"
    let extra = [Snapshot.amberRecordEntityID: record]
    let owned = try makeSnapshot(active: "on", mode: .discharge, end: end, extra: extra)
    XCTAssertEqual(
      owned.overrideState, .active(.init(mode: .discharge, endsAt: end, source: .amberExport)))
    let replaced = try makeSnapshot(
      active: "on", mode: .discharge, end: end.addingTimeInterval(60), extra: extra)
    XCTAssertEqual(
      replaced.overrideState,
      .active(.init(mode: .discharge, endsAt: end.addingTimeInterval(60), source: nil)))
  }

  func testUnconfirmedAmberStartHasNoSource() throws {
    let end = now.addingTimeInterval(3600)
    let snapshot = try makeSnapshot(
      active: "on", mode: .discharge, end: end,
      extra: [
        Snapshot.amberRecordEntityID: "{\"phase\":\"pending\",\"end\":\(end.timeIntervalSince1970)}"
      ])
    XCTAssertEqual(
      snapshot.overrideState, .active(.init(mode: .discharge, endsAt: end, source: nil)))
  }

  func testUnknownOverrideIsNotPresentedAsInactive() throws {
    let snapshot = try makeSnapshot(active: "unknown", autoExport: "off")
    XCTAssertEqual(snapshot.overrideState, .unavailable)
    XCTAssertEqual(snapshot.autoExport, .disabled)
    XCTAssertFalse(snapshot.hasFreshOverride(at: now))
  }

  func testStartRequiresFreshInactiveStateAndValidDuration() throws {
    let snapshot = try makeSnapshot(active: "off")
    let command = HomeAssistantBatteryControlCommand.start(
      mode: .hold, minutes: 1440, powerLimit: nil)
    XCTAssertTrue(command.canSend(from: snapshot, at: now))
    XCTAssertFalse(command.canSend(from: snapshot, at: now.addingTimeInterval(180)))
    XCTAssertFalse(
      HomeAssistantBatteryControlCommand.start(mode: .hold, minutes: 1441, powerLimit: nil).canSend(
        from: snapshot, at: now))
  }

  func testCancellationCannotTargetAReplacedOverride() throws {
    let end = now.addingTimeInterval(3600)
    let expected = Snapshot.ActiveOverride(mode: .hold, endsAt: end, source: nil)
    let actual = try makeSnapshot(active: "on", mode: .charge, end: end)
    XCTAssertFalse(
      HomeAssistantBatteryControlCommand.cancel(expected).canSend(from: actual, at: now))
  }

  func testExpiredOverrideCannotBeCancelledOrReplacedUntilConfirmed() throws {
    let end = now.addingTimeInterval(-1)
    let snapshot = try makeSnapshot(active: "on", mode: .hold, end: end)
    XCTAssertFalse(snapshot.hasFreshOverride(at: now))
    XCTAssertFalse(
      HomeAssistantBatteryControlCommand.start(mode: .hold, minutes: 60, powerLimit: nil).canSend(
        from: snapshot, at: now))
  }

  func testStartingOverrideRequiresFreshMatchingReadback() throws {
    let command = HomeAssistantBatteryControlCommand.start(
      mode: .hold, minutes: 60, powerLimit: nil)
    let end = now.addingTimeInterval(3600)
    let snapshot = try makeSnapshot(active: "on", mode: .hold, end: end)
    XCTAssertTrue(command.isConfirmed(by: snapshot, sentAt: now, now: now))
    XCTAssertFalse(
      command.isConfirmed(
        by: snapshot, sentAt: now.addingTimeInterval(10), now: now.addingTimeInterval(10)))
  }

  func testAutoExportDoesNotDependOnCloudFreshness() throws {
    let snapshot = try makeSnapshot(active: "off", autoExport: "off")
    XCTAssertTrue(
      HomeAssistantBatteryControlCommand.setAutoExport(true).canSend(
        from: snapshot, at: now.addingTimeInterval(300)))
  }

  private func makeSnapshot(
    active: String, mode: HomeAssistantBatteryOverrideMode? = nil, end: Date? = nil,
    autoExport: String = "unknown", extra: [String: String] = [:]
  ) throws -> Snapshot {
    var values = extra
    values[Snapshot.activeEntityID] = active
    values[Snapshot.modeEntityID] = mode?.rawValue ?? "unknown"
    values[Snapshot.endEntityID] = end?.ISO8601Format() ?? "unknown"
    values[Snapshot.cloudUpdateEntityID] = now.ISO8601Format()
    values[Snapshot.autoExportEntityID] = autoExport
    return Snapshot(states: try decodeStates(values))
  }
}

private func decodeStates(_ values: [String: String]) throws -> [HomeAssistantState] {
  let data = try JSONSerialization.data(
    withJSONObject: values.map { key, value in
      ["entity_id": key, "state": value, "attributes": [:]] as [String: Any]
    })
  return try JSONDecoder().decode([HomeAssistantState].self, from: data)
}

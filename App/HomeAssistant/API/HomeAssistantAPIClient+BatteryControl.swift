import Foundation

extension HomeAssistantAPIClient: HomeAssistantBatteryControlControlling {
  func performBatteryControl(
    _ command: HomeAssistantBatteryControlCommand,
    expectedServer: HomeAssistantServerIdentity? = nil
  ) async throws {
    let context = try await session.requestContext(for: expectedServer)
    // Recheck the plant immediately before issuing a write, especially when cancelling an
    // override that may have been replaced by an automation or another device.
    let snapshot = HomeAssistantBatteryControlSnapshot(
      states: try await loadHomeAssistantStates(expectedContext: context))
    guard command.canSend(from: snapshot, at: now()) else {
      throw HomeAssistantAPIError.staleOperation
    }
    try Task.checkCancellation()
    let encoder = JSONEncoder()
    let path: String
    let body: Data
    switch command {
    case .start(let mode, let minutes, let powerLimit):
      path = "api/services/sigen_mysigen/start_battery_override"
      body = try encoder.encode(
        BatteryOverrideRequest(mode: mode.rawValue, duration: minutes, powerLimit: powerLimit))
    case .cancel:
      path = "api/services/sigen_mysigen/cancel_battery_override"
      body = try encoder.encode(BatteryOverrideCancelRequest())
    case .setAutoExport(let enabled):
      path = "api/services/input_boolean/\(enabled ? "turn_on" : "turn_off")"
      body = try encoder.encode(
        AutoBatteryExportRequest(entityID: HomeAssistantBatteryControlSnapshot.autoExportEntityID))
    }
    // The integration selects its sole configured plant and rejects an ambiguous selection.
    _ = try await session.authenticatedPOST(
      path: path, body: body, expectedContext: context)
  }
}

private struct BatteryOverrideRequest: Encodable {
  let mode: String
  let duration: Int
  let powerLimit: Double?

  enum CodingKeys: String, CodingKey {
    case mode, duration
    case powerLimit = "power_limit"
  }
}

private struct BatteryOverrideCancelRequest: Encodable {}

private struct AutoBatteryExportRequest: Encodable {
  let entityID: String

  enum CodingKeys: String, CodingKey {
    case entityID = "entity_id"
  }
}

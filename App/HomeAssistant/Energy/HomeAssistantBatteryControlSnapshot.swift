import Foundation

enum HomeAssistantBatteryOverrideMode: String, CaseIterable, Equatable, Sendable {
  case hold = "hold_battery"
  case charge = "charging"
  case discharge = "discharging"
  case selfConsumption = "self_consumption"
}

struct HomeAssistantBatteryControlSnapshot: Equatable, Sendable {
  enum Source: Equatable, Sendable {
    case overnightEVCharging
    case amberExport
  }

  struct ActiveOverride: Equatable, Sendable {
    let mode: HomeAssistantBatteryOverrideMode
    let endsAt: Date
    let source: Source?

    func isSameOverride(as other: Self) -> Bool {
      mode == other.mode && endsAt == other.endsAt
    }
  }

  enum OverrideState: Equatable, Sendable {
    case absent
    case unavailable
    case inactive
    case active(ActiveOverride)
  }

  enum AutoExport: Equatable, Sendable {
    case absent
    case unavailable
    case enabled
    case disabled

    var value: Bool? {
      switch self {
      case .enabled: true
      case .disabled: false
      case .absent, .unavailable: nil
      }
    }
  }

  static let activeEntityID = "binary_sensor.sigen_plant_battery_override_active_mysigen"
  static let modeEntityID = "sensor.sigen_plant_battery_override_mode_mysigen"
  static let endEntityID = "sensor.sigen_plant_battery_override_end_time_mysigen"
  static let cloudUpdateEntityID = "sensor.sigen_plant_last_update_mysigen"
  static let autoExportEntityID = "input_boolean.amber_battery_export_enabled"
  static let evPhaseEntityID = "input_select.ev_overnight_override_phase"
  static let evEndEntityID = "input_text.ev_overnight_override_until"
  static let amberRecordEntityID = "input_text.amber_export_override_record"
  static let cloudFreshness: TimeInterval = 180

  let overrideState: OverrideState
  let cloudUpdatedAt: Date?
  let autoExport: AutoExport

  static let absent = Self(overrideState: .absent, cloudUpdatedAt: nil, autoExport: .absent)

  var isPresent: Bool { overrideState != .absent || autoExport != .absent }

  func hasFreshOverride(at now: Date) -> Bool {
    guard let cloudUpdatedAt else { return false }
    let age = now.timeIntervalSince(cloudUpdatedAt)
    guard age >= 0, age < Self.cloudFreshness else { return false }
    switch overrideState {
    case .inactive: return true
    case .active(let active): return active.endsAt > now
    case .absent, .unavailable: return false
    }
  }
}

extension HomeAssistantBatteryControlSnapshot {
  init(states: [HomeAssistantState]) {
    let relevantIDs = Set([
      Self.activeEntityID, Self.modeEntityID, Self.endEntityID, Self.cloudUpdateEntityID,
      Self.autoExportEntityID, Self.evPhaseEntityID, Self.evEndEntityID, Self.amberRecordEntityID,
    ])
    let statesByID = Dictionary(
      states.lazy.filter { relevantIDs.contains($0.entityID) }.map { ($0.entityID, $0.state) },
      uniquingKeysWith: { _, latest in latest }
    )
    let cloudUpdatedAt = Self.date(statesByID[Self.cloudUpdateEntityID])
    self.init(
      overrideState: Self.overrideState(statesByID),
      cloudUpdatedAt: cloudUpdatedAt,
      autoExport: Self.autoExport(statesByID[Self.autoExportEntityID])
    )
  }

  private static func overrideState(_ states: [String: String]) -> OverrideState {
    switch states[activeEntityID] {
    case nil:
      return .absent
    case "off":
      return .inactive
    case "on":
      guard let mode = states[modeEntityID].flatMap(HomeAssistantBatteryOverrideMode.init),
        let endsAt = date(states[endEntityID])
      else { return .unavailable }
      return .active(
        ActiveOverride(mode: mode, endsAt: endsAt, source: source(states, mode, endsAt)))
    default:
      return .unavailable
    }
  }

  private static func source(
    _ states: [String: String], _ mode: HomeAssistantBatteryOverrideMode, _ endsAt: Date
  ) -> Source? {
    // The automations persist ownership in Home Assistant. Match the actual mode and expiry,
    // and require confirmed ownership so an old or merely attempted command cannot claim it.
    if mode == .selfConsumption, states[evPhaseEntityID] == "Active",
      let expectedEnd = date(states[evEndEntityID]),
      abs(expectedEnd.timeIntervalSince(endsAt)) <= 90
    {
      return .overnightEVCharging
    }
    if mode == .discharge,
      let value = states[amberRecordEntityID],
      let record = try? JSONDecoder().decode(AmberOwnership.self, from: Data(value.utf8)),
      ["owned", "cancelling"].contains(record.phase),
      abs(record.end - endsAt.timeIntervalSince1970) < 0.001
    {
      return .amberExport
    }
    return nil
  }

  private static func autoExport(_ value: String?) -> AutoExport {
    switch value {
    case nil: .absent
    case "on": .enabled
    case "off": .disabled
    default: .unavailable
    }
  }

  private static func date(_ value: String?) -> Date? {
    guard let value else { return nil }
    return (try? Date(value, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
      ?? (try? Date(value, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: false)))
  }
}

private struct AmberOwnership: Decodable {
  let phase: String
  let end: TimeInterval
}

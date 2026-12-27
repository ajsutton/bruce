import Foundation

enum HomeAssistantBatteryControlCommand: Equatable, Sendable {
  case start(mode: HomeAssistantBatteryOverrideMode, minutes: Int, powerLimit: Double?)
  case cancel(HomeAssistantBatteryControlSnapshot.ActiveOverride)
  case setAutoExport(Bool)

  var isOverrideCommand: Bool {
    switch self {
    case .start, .cancel: true
    case .setAutoExport: false
    }
  }

  func canSend(from snapshot: HomeAssistantBatteryControlSnapshot, at now: Date) -> Bool {
    switch self {
    case .start(let mode, let minutes, let powerLimit):
      guard snapshot.overrideState == .inactive, snapshot.hasFreshOverride(at: now),
        (1...1440).contains(minutes)
      else { return false }
      guard let powerLimit else { return true }
      return (mode == .charge || mode == .discharge) && powerLimit.isFinite
        && (0.1...100).contains(powerLimit)
    case .cancel(let expected):
      guard snapshot.hasFreshOverride(at: now), case .active(let actual) = snapshot.overrideState
      else { return false }
      return expected.isSameOverride(as: actual)
    case .setAutoExport(let enabled):
      guard let value = snapshot.autoExport.value else { return false }
      return enabled != value
    }
  }

  func isConfirmed(
    by snapshot: HomeAssistantBatteryControlSnapshot, sentAt: Date, now: Date
  ) -> Bool {
    if isOverrideCommand {
      guard snapshot.hasFreshOverride(at: now),
        let cloudUpdatedAt = snapshot.cloudUpdatedAt,
        cloudUpdatedAt >= sentAt.addingTimeInterval(-1)
      else { return false }
    }
    switch self {
    case .start(let mode, let minutes, _):
      guard case .active(let active) = snapshot.overrideState, active.mode == mode else {
        return false
      }
      let expected = sentAt.addingTimeInterval(Double(minutes) * 60)
      return abs(active.endsAt.timeIntervalSince(expected)) <= 90
    case .cancel:
      return snapshot.overrideState == .inactive
    case .setAutoExport(let enabled):
      return snapshot.autoExport.value == enabled
    }
  }
}

protocol HomeAssistantBatteryControlControlling: Sendable {
  func performBatteryControl(
    _ command: HomeAssistantBatteryControlCommand, expectedServer: HomeAssistantServerIdentity?
  ) async throws
}

import Foundation

final class DemoBatteryControl: HomeAssistantStateLoading, HomeAssistantBatteryControlControlling {
  private typealias Snapshot = HomeAssistantBatteryControlSnapshot
  private let state: DemoValue<Snapshot>

  init(now: Date = .now, withOverride: Bool = true) {
    state = DemoValue(Self.initialSnapshot(now: now, withOverride: withOverride))
  }

  @MainActor func makeStore() -> HomeAssistantBatteryControlStore {
    HomeAssistantBatteryControlStore(
      states: self, controller: self, snapshot: state.value, isLive: true)
  }

  func stateUpdates() async -> HomeAssistantBufferedUpdateStream<HomeAssistantStateUpdate> {
    HomeAssistantBufferedUpdateStream { [state] continuation in
      let generation = UUID()
      let observer = state.observe { snapshot in
        do {
          continuation.yield(.live(try Self.entities(snapshot), generation: generation))
        } catch {
          continuation.finish(throwing: error)
        }
      }
      let clockTask = Task {
        while !Task.isCancelled {
          do {
            try await Task.sleep(for: .seconds(30))
            state.update { $0 = Self.updated($0, at: .now) }
          } catch {
            break
          }
        }
      }
      continuation.onTermination = { [weak state] _ in
        clockTask.cancel()
        state?.removeObserver(observer)
      }
    }
  }

  func performBatteryControl(
    _ command: HomeAssistantBatteryControlCommand, expectedServer: HomeAssistantServerIdentity?
  ) async throws {
    try Task.checkCancellation()
    let now = Date.now
    try state.update { snapshot in
      guard command.canSend(from: snapshot, at: now) else {
        throw HomeAssistantAPIError.staleOperation
      }
      switch command {
      case .start(let mode, let minutes, _):
        snapshot = Snapshot(
          overrideState: .active(
            .init(mode: mode, endsAt: now.addingTimeInterval(Double(minutes) * 60), source: nil)),
          cloudUpdatedAt: now, autoExport: snapshot.autoExport)
      case .cancel:
        snapshot = Snapshot(
          overrideState: .inactive, cloudUpdatedAt: now, autoExport: snapshot.autoExport)
      case .setAutoExport(let enabled):
        snapshot = Snapshot(
          overrideState: snapshot.overrideState, cloudUpdatedAt: now,
          autoExport: enabled ? .enabled : .disabled)
      }
    }
  }

  private static func initialSnapshot(now: Date, withOverride: Bool) -> Snapshot {
    Snapshot(
      overrideState: withOverride
        ? .active(
          .init(
            mode: .selfConsumption, endsAt: now.addingTimeInterval(45 * 60),
            source: .overnightEVCharging))
        : .inactive,
      cloudUpdatedAt: now, autoExport: .enabled
    )
  }

  private static func updated(_ snapshot: Snapshot, at now: Date) -> Snapshot {
    let overrideState: Snapshot.OverrideState
    if case .active(let active) = snapshot.overrideState, active.endsAt <= now {
      overrideState = .inactive
    } else {
      overrideState = snapshot.overrideState
    }
    return Snapshot(
      overrideState: overrideState, cloudUpdatedAt: now, autoExport: snapshot.autoExport)
  }

  private static func entities(_ snapshot: Snapshot) throws -> [HomeAssistantState] {
    let time = snapshot.cloudUpdatedAt ?? .now
    let timestamp = time.ISO8601Format(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    var values = [
      Snapshot.cloudUpdateEntityID: timestamp,
      Snapshot.autoExportEntityID: snapshot.autoExport == .enabled ? "on" : "off",
    ]
    if case .active(let active) = snapshot.overrideState {
      values[Snapshot.activeEntityID] = "on"
      values[Snapshot.modeEntityID] = active.mode.rawValue
      let end = active.endsAt.ISO8601Format(
        Date.ISO8601FormatStyle(includingFractionalSeconds: true))
      values[Snapshot.endEntityID] = end
      if active.source == .overnightEVCharging {
        values[Snapshot.evPhaseEntityID] = "Active"
        values[Snapshot.evEndEntityID] = end
      }
    } else {
      values[Snapshot.activeEntityID] = "off"
    }
    let data = try JSONSerialization.data(
      withJSONObject: values.map { key, value in
        ["entity_id": key, "state": value, "attributes": [:], "last_updated": timestamp]
          as [String: Any]
      })
    return try JSONDecoder().decode([HomeAssistantState].self, from: data)
  }
}

import SwiftUI

struct HomeAssistantClimateZoneCard: View, Equatable {
  private let temperatureCard: HomeAssistantTemperatureCard

  init(
    reading: HomeAssistantTemperatureReading,
    mode: BruceMode,
    store: HomeAssistantTemperatureStore,
    freshness: HomeAssistantTemperatureFreshness,
    targetValueFractionLength: Int
  ) {
    let setPower: (Bool) -> Void = { isOn in
      Task { await store.setPower(for: reading, isOn: isOn) }
    }
    temperatureCard = HomeAssistantTemperatureCard(
      reading: reading, mode: mode,
      showsControl: reading.kind == .zone && store.supportsControl,
      isControlEnabled: store.canControl(reading),
      isControlling: store.isControllingClimateState(entityID: reading.id),
      isAdjustmentControlling: store.isAdjusting(entityID: reading.id),
      freshness: freshness,
      showsAdjustmentControl: reading.kind == .zone && reading.adjustmentValue != nil
        && store.supportsControl,
      adjustmentFractionLength: reading.isSensorlessZone ? 0 : targetValueFractionLength,
      setPower: setPower,
      adjust: { [entityID = reading.id] direction in
        MainActor.assumeIsolated {
          store.adjust(direction, entityID: entityID)
        }
      }
    )
  }

  var body: some View {
    temperatureCard
  }

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.temperatureCard == rhs.temperatureCard
  }
}

import SwiftUI

struct ZoneAdjustmentControl: View {
  typealias Action = @Sendable (HomeAssistantTemperatureReading.AdjustmentDirection) -> Void

  let reading: HomeAssistantTemperatureReading
  let mode: BruceMode
  let isEnabled: Bool
  let freshness: HomeAssistantTemperatureFreshness
  let fractionLength: Int
  let adjust: Action

  private var style: TemperatureCardStyle {
    TemperatureCardStyle(reading: reading, mode: mode)
  }

  private var copy: TemperatureCopy {
    TemperatureCopy(mode: mode)
  }

  private var isAdjustmentEnabled: Bool {
    guard isEnabled else { return false }
    guard reading.isSensorlessZone else { return true }
    guard let opening = reading.opening, let value = opening.value else { return false }
    return opening.canSetValue(value)
  }

  @ViewBuilder
  var body: some View {
    let canIncrease = reading.adjustedValue(in: .increase) != nil
    let canDecrease = reading.adjustedValue(in: .decrease) != nil

    #if os(iOS)
      ZStack(alignment: .trailing) {
        VStack(spacing: 0) {
          adjustmentSymbol(systemName: "chevron.up", canAdjust: canIncrease)
          adjustmentSymbol(systemName: "chevron.down", canAdjust: canDecrease)
        }
        .accessibilityHidden(true)

        VStack(spacing: 0) {
          adjustmentButton(
            accessibilityLabel: reading.isSensorlessZone
              ? copy.increaseVent(name: reading.name) : copy.increaseTarget(name: reading.name),
            direction: .increase,
            canAdjust: canIncrease
          )
          adjustmentButton(
            accessibilityLabel: reading.isSensorlessZone
              ? copy.decreaseVent(name: reading.name) : copy.decreaseTarget(name: reading.name),
            direction: .decrease,
            canAdjust: canDecrease
          )
        }
      }
      .frame(width: 84, height: 88)
    #else
      Stepper(
        label: { EmptyView() },
        onIncrement: canIncrease ? { adjust(.increase) } : nil,
        onDecrement: canDecrease ? { adjust(.decrease) } : nil
      )
      .labelsHidden()
      .disabled(!isAdjustmentEnabled || (!canIncrease && !canDecrease))
      .accessibilityLabel(
        reading.isSensorlessZone
          ? copy.opening(name: reading.name) : copy.target(name: reading.name)
      )
      .accessibilityValue(valueAccessibilityValue)
      .tint(style.controlTint)
      .foregroundStyle(style.primaryForeground)
    #endif
  }

  #if os(iOS)
    private func adjustmentSymbol(
      systemName: String,
      canAdjust: Bool
    ) -> some View {
      Image(systemName: systemName)
        .font(.caption.weight(.semibold))
        .foregroundStyle(style.controlTint)
        .frame(width: 16, height: 44)
        .opacity(isAdjustmentEnabled && canAdjust ? 1 : 0.35)
    }

    private func adjustmentButton(
      accessibilityLabel: String,
      direction: HomeAssistantTemperatureReading.AdjustmentDirection,
      canAdjust: Bool
    ) -> some View {
      Button {
        adjust(direction)
      } label: {
        Color.clear
          .frame(width: 84, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(!isAdjustmentEnabled || !canAdjust)
      .accessibilityLabel(accessibilityLabel)
      .accessibilityValue(valueAccessibilityValue)
    }

  #endif

  private var valueAccessibilityValue: String {
    guard let value = reading.adjustmentValue else {
      return copy.unavailable
    }
    let formattedValue = value.formatted(
      .number.precision(.fractionLength(reading.isSensorlessZone ? 0 : fractionLength))
    )
    let presentedValue = "\(formattedValue)\(reading.adjustmentUnit ?? "")"
    return copy.freshnessValue(presentedValue, freshness: freshness)
  }
}

import SwiftUI

extension HomeEnergyMetricPresentation {
  static func battery(
    stateOfCharge: Double?,
    powerKilowatts: Double?,
    mode: BruceMode,
    locale: Locale = .current
  ) -> Self {
    let copy = HomeEnergyCopy(mode: mode)
    return Self(
      title: stateOfCharge == nil ? copy.batteryUnavailable : copy.battery,
      value: stateOfCharge == nil ? "—" : percentage(stateOfCharge, copy: copy, locale: locale),
      icon: batteryIcon(stateOfCharge),
      color: batteryColor(stateOfCharge),
      accessibilityLabel:
        stateOfCharge == nil
        ? copy.batteryUnavailableAccessibility
        : copy.batteryAccessibility,
      supplementaryReading: batteryPowerReading(
        powerKilowatts,
        copy: copy,
        hasStateOfCharge: stateOfCharge != nil,
        locale: locale
      ),
      primaryAccessibilityValue: percentage(stateOfCharge, copy: copy, locale: locale)
    )
  }

  private static func batteryPowerReading(
    _ kilowatts: Double?,
    copy: HomeEnergyCopy,
    hasStateOfCharge: Bool,
    locale: Locale
  ) -> SupplementaryReading {
    guard
      let chargingPower = HomeAssistantHomeEnergySnapshot.batteryChargePowerForDisplay(kilowatts)
    else {
      return SupplementaryReading(
        value: "—",
        color: .secondary,
        accessibilityValue: hasStateOfCharge ? copy.batteryPowerUnavailableAccessibility : nil
      )
    }
    let value =
      chargingPower.formatted(
        .number.locale(locale).precision(.fractionLength(1)).sign(
          strategy: .always(includingZero: false))
      ) + " kW"
    let color: Color
    let direction: String
    switch chargingPower {
    case 0:
      color = .secondary
      direction = copy.batteryIdleAccessibility
    case 0...:
      color = .green
      direction = copy.batteryChargingAccessibility
    default:
      color = .red
      direction = copy.batteryDischargingAccessibility
    }
    return SupplementaryReading(
      value: value, color: color, accessibilityValue: "\(direction), \(value)"
    )
  }

  private static func percentage(
    _ value: Double?,
    copy: HomeEnergyCopy,
    locale: Locale
  ) -> String {
    guard let value else { return copy.unavailable }
    return value.formatted(
      .percent
        .locale(locale)
        .scale(1)
        .precision(.fractionLength(0))
    )
  }

  private static func batteryIcon(_ value: Double?) -> String {
    guard let value else { return "battery.0percent" }
    switch value {
    case 75...:
      return "battery.100percent"
    case 50...:
      return "battery.75percent"
    case 25...:
      return "battery.50percent"
    default:
      return "battery.25percent"
    }
  }

  private static func batteryColor(_ value: Double?) -> Color {
    guard let value else { return .secondary }
    if value < 20 {
      return .red
    }
    if value < 50 {
      return .orange
    }
    return .green
  }
}

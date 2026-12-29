import SwiftUI

struct HomeEnergyMetricPresentation {
  struct SupplementaryReading {
    let value: String
    let color: Color
    let accessibilityValue: String?
  }

  let title: String
  let value: String
  let icon: String
  let color: Color
  let accessibilityLabel: String
  let statusText: String?
  let isUpdating: Bool
  let updateFailed: Bool
  let supplementaryReading: SupplementaryReading?
  let accessibilityValue: String

  init(
    title: String,
    value: String,
    icon: String,
    color: Color,
    accessibilityLabel: String,
    statusText: String? = nil,
    isUpdating: Bool = false,
    updateFailed: Bool = false,
    supplementaryReading: SupplementaryReading? = nil,
    primaryAccessibilityValue: String? = nil
  ) {
    self.title = title
    self.value = value
    self.icon = icon
    self.color = color
    self.accessibilityLabel = accessibilityLabel
    self.statusText = statusText
    self.isUpdating = isUpdating
    self.updateFailed = updateFailed
    self.supplementaryReading = supplementaryReading
    let primaryValue = primaryAccessibilityValue ?? value
    if let supplementaryValue = supplementaryReading?.accessibilityValue {
      accessibilityValue = "\(primaryValue), \(supplementaryValue)"
    } else {
      accessibilityValue = primaryValue
    }
  }

  static func pv(
    kilowatts: Double?,
    mode: BruceMode,
    locale: Locale = .current
  ) -> Self {
    let copy = HomeEnergyCopy(mode: mode)
    return Self(
      title: kilowatts == nil ? copy.pvGenerationUnavailable : copy.pvGeneration,
      value: power(kilowatts, copy: copy, locale: locale),
      icon: "sun.max.fill",
      color: kilowatts == nil ? .secondary : .orange,
      accessibilityLabel:
        kilowatts == nil
        ? copy.pvGenerationUnavailableAccessibility
        : copy.pvGenerationAccessibility
    )
  }

  static func consumption(
    kilowatts: Double?,
    mode: BruceMode,
    locale: Locale = .current
  ) -> Self {
    let copy = HomeEnergyCopy(mode: mode)
    return Self(
      title: kilowatts == nil ? copy.usageUnavailable : copy.usage,
      value: power(kilowatts, copy: copy, locale: locale),
      icon: "house.fill",
      color: kilowatts == nil ? .secondary : .blue,
      accessibilityLabel:
        kilowatts == nil
        ? copy.usageUnavailableAccessibility
        : copy.usageAccessibility
    )
  }

  static func grid(
    kilowatts: Double?,
    mode: BruceMode,
    locale: Locale = .current
  ) -> Self {
    let copy = HomeEnergyCopy(mode: mode)
    guard let kilowatts else {
      return Self(
        title: copy.grid,
        value: copy.unavailable,
        icon: "bolt.horizontal.circle",
        color: .secondary,
        accessibilityLabel: copy.gridAccessibility
      )
    }
    if kilowatts <= -0.1 {
      return Self(
        title: copy.gridExport,
        value: power(abs(kilowatts), copy: copy, locale: locale),
        icon: "arrow.up.right",
        color: .green,
        accessibilityLabel: copy.gridExportAccessibility
      )
    }
    if kilowatts >= 0.1 {
      return Self(
        title: copy.gridImport,
        value: power(kilowatts, copy: copy, locale: locale),
        icon: "arrow.down.left",
        color: .orange,
        accessibilityLabel: copy.gridImportAccessibility
      )
    }
    return Self(
      title: copy.gridIdle,
      value: power(0, copy: copy, locale: locale),
      icon: "equal",
      color: .secondary,
      accessibilityLabel: copy.gridIdleAccessibility
    )
  }

  static func generalPrice(
    dollarsPerKilowattHour: Double?,
    mode: BruceMode,
    locale: Locale = .current
  ) -> Self {
    let copy = HomeEnergyCopy(mode: mode)
    return Self(
      title:
        dollarsPerKilowattHour == nil
        ? copy.generalPriceUnavailable
        : copy.generalPrice,
      value: price(dollarsPerKilowattHour, copy: copy, locale: locale),
      icon: "bolt.fill",
      color: dollarsPerKilowattHour == nil ? .secondary : .orange,
      accessibilityLabel:
        dollarsPerKilowattHour == nil
        ? copy.generalPriceUnavailableAccessibility
        : copy.generalPriceAccessibility
    )
  }

  static func feedInPrice(
    dollarsPerKilowattHour: Double?,
    mode: BruceMode,
    locale: Locale = .current
  ) -> Self {
    let copy = HomeEnergyCopy(mode: mode)
    if let dollarsPerKilowattHour, dollarsPerKilowattHour < 0 {
      return Self(
        title: copy.feedInCharge,
        value: price(abs(dollarsPerKilowattHour), copy: copy, locale: locale),
        icon: "exclamationmark.triangle.fill",
        color: .orange,
        accessibilityLabel: copy.feedInChargeAccessibility
      )
    }
    return Self(
      title:
        dollarsPerKilowattHour == nil
        ? copy.feedInPriceUnavailable
        : copy.feedInPrice,
      value: price(dollarsPerKilowattHour, copy: copy, locale: locale),
      icon: "arrow.up.right.circle.fill",
      color: dollarsPerKilowattHour == nil ? .secondary : .green,
      accessibilityLabel:
        dollarsPerKilowattHour == nil
        ? copy.feedInPriceUnavailableAccessibility
        : copy.feedInPriceAccessibility
    )
  }

  private static func power(
    _ kilowatts: Double?,
    copy: HomeEnergyCopy,
    locale: Locale
  ) -> String {
    guard let kilowatts else { return copy.unavailable }
    return
      "\(kilowatts.formatted(.number.locale(locale).precision(.fractionLength(1)))) kW"
  }

  private static func price(
    _ dollarsPerKilowattHour: Double?,
    copy: HomeEnergyCopy,
    locale: Locale
  ) -> String {
    guard let dollarsPerKilowattHour else { return copy.unavailable }
    let cents = (dollarsPerKilowattHour * 100).formatted(
      .number
        .locale(locale)
        .precision(.fractionLength(0...1))
    )
    return "\(cents)¢/kWh"
  }

}

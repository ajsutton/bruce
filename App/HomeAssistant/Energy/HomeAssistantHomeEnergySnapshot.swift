import Foundation

enum HomeAssistantRollingEnergyMetricStatus: Equatable, Sendable {
  case current
  case refreshing
  case failed
}

struct HomeAssistantHomeEnergySnapshot: Equatable, Sendable {
  static let pvPowerEntityID = "sensor.sigen_plant_pv_power"
  static let batteryStateOfChargeEntityID =
    "sensor.sigen_plant_battery_state_of_charge"
  static let batteryPowerEntityID = "sensor.sigen_plant_battery_power"
  static let homeConsumptionEntityID = "sensor.sigen_plant_consumed_power"
  static let gridPowerEntityID = "sensor.sigen_plant_grid_active_power"
  static let gridExportLimitationEntityID = "number.sigen_plant_grid_export_limitation"
  static let generalPriceEntityID =
    "sensor.01krmdgkh60wyckeepvgtbbgv3_general_price"
  static let feedInPriceEntityID =
    "sensor.01krmdgkh60wyckeepvgtbbgv3_feed_in_price"
  static let importCostEntityID =
    "sensor.sigen_plant_total_imported_energy_cost"
  static let feedInEarningsEntityID =
    "sensor.sigen_plant_total_exported_energy_compensation"

  let pvPowerKilowatts: Double?
  let batteryStateOfCharge: Double?
  let batteryPowerKilowatts: Double?
  let homeConsumptionKilowatts: Double?
  let gridPowerKilowatts: Double?
  let gridExportLimitationKilowatts: Double?
  let generalPriceDollarsPerKilowattHour: Double?
  let feedInPriceDollarsPerKilowattHour: Double?
  let importCostLast24HoursDollars: Double?
  let feedInEarningsLast24HoursDollars: Double?
  let importCostLast24HoursStatus: HomeAssistantRollingEnergyMetricStatus
  let feedInEarningsLast24HoursStatus: HomeAssistantRollingEnergyMetricStatus
  let importCostLast24HoursCapturedAt: Date?
  let feedInEarningsLast24HoursCapturedAt: Date?

  init(
    pvPowerKilowatts: Double?,
    batteryStateOfCharge: Double?,
    batteryPowerKilowatts: Double? = nil,
    homeConsumptionKilowatts: Double?,
    gridPowerKilowatts: Double?,
    gridExportLimitationKilowatts: Double? = nil,
    generalPriceDollarsPerKilowattHour: Double?,
    feedInPriceDollarsPerKilowattHour: Double?,
    importCostLast24HoursDollars: Double? = nil,
    feedInEarningsLast24HoursDollars: Double? = nil,
    importCostLast24HoursStatus: HomeAssistantRollingEnergyMetricStatus = .current,
    feedInEarningsLast24HoursStatus: HomeAssistantRollingEnergyMetricStatus = .current,
    importCostLast24HoursCapturedAt: Date? = nil,
    feedInEarningsLast24HoursCapturedAt: Date? = nil
  ) {
    self.pvPowerKilowatts = pvPowerKilowatts
    self.batteryStateOfCharge = batteryStateOfCharge
    self.batteryPowerKilowatts = batteryPowerKilowatts
    self.homeConsumptionKilowatts = homeConsumptionKilowatts
    self.gridPowerKilowatts = gridPowerKilowatts
    self.gridExportLimitationKilowatts = gridExportLimitationKilowatts
    self.generalPriceDollarsPerKilowattHour = generalPriceDollarsPerKilowattHour
    self.feedInPriceDollarsPerKilowattHour = feedInPriceDollarsPerKilowattHour
    self.importCostLast24HoursDollars = importCostLast24HoursDollars
    self.feedInEarningsLast24HoursDollars = feedInEarningsLast24HoursDollars
    self.importCostLast24HoursStatus = importCostLast24HoursStatus
    self.feedInEarningsLast24HoursStatus = feedInEarningsLast24HoursStatus
    self.importCostLast24HoursCapturedAt = importCostLast24HoursCapturedAt
    self.feedInEarningsLast24HoursCapturedAt = feedInEarningsLast24HoursCapturedAt
  }

  static let unavailable = HomeAssistantHomeEnergySnapshot(
    pvPowerKilowatts: nil,
    batteryStateOfCharge: nil,
    batteryPowerKilowatts: nil,
    homeConsumptionKilowatts: nil,
    gridPowerKilowatts: nil,
    generalPriceDollarsPerKilowattHour: nil,
    feedInPriceDollarsPerKilowattHour: nil,
    importCostLast24HoursDollars: nil,
    feedInEarningsLast24HoursDollars: nil
  )

  var isGridExportDisabled: Bool { gridExportLimitationKilowatts == 0 }

  var hasReadings: Bool {
    pvPowerKilowatts != nil
      || batteryStateOfCharge != nil
      || batteryPowerKilowatts != nil
      || homeConsumptionKilowatts != nil
      || gridPowerKilowatts != nil
      || generalPriceDollarsPerKilowattHour != nil
      || feedInPriceDollarsPerKilowattHour != nil
      || importCostLast24HoursDollars != nil
      || feedInEarningsLast24HoursDollars != nil
  }

  func hasAvailabilityTransition(from previous: Self) -> Bool {
    [
      pvPowerKilowatts != nil,
      batteryStateOfCharge != nil,
      batteryPowerKilowatts != nil,
      homeConsumptionKilowatts != nil,
      gridPowerKilowatts != nil,
      gridExportLimitationKilowatts != nil,
      generalPriceDollarsPerKilowattHour != nil,
      feedInPriceDollarsPerKilowattHour != nil,
      importCostLast24HoursDollars != nil,
      feedInEarningsLast24HoursDollars != nil,
    ] != [
      previous.pvPowerKilowatts != nil,
      previous.batteryStateOfCharge != nil,
      previous.batteryPowerKilowatts != nil,
      previous.homeConsumptionKilowatts != nil,
      previous.gridPowerKilowatts != nil,
      previous.gridExportLimitationKilowatts != nil,
      previous.generalPriceDollarsPerKilowattHour != nil,
      previous.feedInPriceDollarsPerKilowattHour != nil,
      previous.importCostLast24HoursDollars != nil,
      previous.feedInEarningsLast24HoursDollars != nil,
    ]
  }

  func hasSamePresentation(as other: Self) -> Bool {
    Self.quantize(pvPowerKilowatts, scale: 10)
      == Self.quantize(other.pvPowerKilowatts, scale: 10)
      && Self.batteryPresentation(batteryStateOfCharge)
        == Self.batteryPresentation(other.batteryStateOfCharge)
      && Self.batteryChargePowerForDisplay(batteryPowerKilowatts)
        == Self.batteryChargePowerForDisplay(other.batteryPowerKilowatts)
      && Self.quantize(homeConsumptionKilowatts, scale: 10)
        == Self.quantize(other.homeConsumptionKilowatts, scale: 10)
      && Self.gridPresentation(gridPowerKilowatts)
        == Self.gridPresentation(other.gridPowerKilowatts)
      && isGridExportDisabled == other.isGridExportDisabled
      && Self.pricePresentation(generalPriceDollarsPerKilowattHour)
        == Self.pricePresentation(other.generalPriceDollarsPerKilowattHour)
      && Self.feedInPresentation(feedInPriceDollarsPerKilowattHour)
        == Self.feedInPresentation(other.feedInPriceDollarsPerKilowattHour)
      && Self.quantize(importCostLast24HoursDollars, scale: 100)
        == Self.quantize(other.importCostLast24HoursDollars, scale: 100)
      && Self.quantize(feedInEarningsLast24HoursDollars, scale: 100)
        == Self.quantize(other.feedInEarningsLast24HoursDollars, scale: 100)
      && importCostLast24HoursStatus == other.importCostLast24HoursStatus
      && feedInEarningsLast24HoursStatus == other.feedInEarningsLast24HoursStatus
  }

  func replacingRollingTotals(
    _ totals: HomeAssistantRollingEnergyTotals?,
    importStatus: HomeAssistantRollingEnergyMetricStatus? = nil,
    feedInStatus: HomeAssistantRollingEnergyMetricStatus? = nil
  ) -> Self {
    Self(
      pvPowerKilowatts: pvPowerKilowatts,
      batteryStateOfCharge: batteryStateOfCharge,
      batteryPowerKilowatts: batteryPowerKilowatts,
      homeConsumptionKilowatts: homeConsumptionKilowatts,
      gridPowerKilowatts: gridPowerKilowatts,
      gridExportLimitationKilowatts: gridExportLimitationKilowatts,
      generalPriceDollarsPerKilowattHour: generalPriceDollarsPerKilowattHour,
      feedInPriceDollarsPerKilowattHour: feedInPriceDollarsPerKilowattHour,
      importCostLast24HoursDollars: totals?.importCostDollars,
      feedInEarningsLast24HoursDollars: totals?.feedInEarningsDollars,
      importCostLast24HoursStatus: importStatus ?? importCostLast24HoursStatus,
      feedInEarningsLast24HoursStatus:
        feedInStatus ?? feedInEarningsLast24HoursStatus,
      importCostLast24HoursCapturedAt:
        totals?.importCapturedAt ?? importCostLast24HoursCapturedAt,
      feedInEarningsLast24HoursCapturedAt:
        totals?.feedInCapturedAt ?? feedInEarningsLast24HoursCapturedAt
    )
  }

  private static func quantize(_ value: Double?, scale: Double) -> Double? {
    value.map { ($0 * scale).rounded(.toNearestOrEven) / scale }
  }

  /// The battery card presents charging as positive, reversing the flow chart's sign convention.
  static func batteryChargePowerForDisplay(_ kilowatts: Double?) -> Double? {
    guard let rounded = quantize(kilowatts, scale: 10) else { return nil }
    return rounded == 0 ? 0 : -rounded
  }

  private static func pricePresentation(_ value: Double?) -> String? {
    value.map {
      ($0 * 100).formatted(
        .number
          .locale(.current)
          .precision(.fractionLength(0...1))
      )
    }
  }

  private struct BatteryPresentation: Equatable {
    let value: Double
    let band: Int
  }

  private static func batteryPresentation(
    _ value: Double?
  ) -> BatteryPresentation? {
    guard let value else { return nil }
    let band =
      switch value {
      case ..<20: 0
      case ..<25: 1
      case ..<50: 2
      case ..<75: 3
      default: 4
      }
    return BatteryPresentation(
      value: quantize(value, scale: 1) ?? value,
      band: band
    )
  }

  private enum GridPresentation: Equatable {
    case exporting(Double)
    case idle
    case importing(Double)
  }

  private static func gridPresentation(_ value: Double?) -> GridPresentation? {
    guard let value else { return nil }
    if value <= -0.1 {
      return .exporting(quantize(abs(value), scale: 10) ?? abs(value))
    }
    if value >= 0.1 {
      return .importing(quantize(value, scale: 10) ?? value)
    }
    return .idle
  }

  private struct FeedInPresentation: Equatable {
    let value: String
    let isCharge: Bool
  }

  private static func feedInPresentation(
    _ value: Double?
  ) -> FeedInPresentation? {
    guard let value else { return nil }
    return FeedInPresentation(
      value: pricePresentation(abs(value)) ?? "",
      isCharge: value < 0
    )
  }
}

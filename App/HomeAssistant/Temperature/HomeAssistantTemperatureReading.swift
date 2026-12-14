import Foundation

struct HomeAssistantTemperatureReading: Equatable, Identifiable, Sendable {
  enum ClimateMode: String, CaseIterable, Equatable, Hashable, Sendable {
    case automatic = "auto"
    case cooling = "cool"
    case drying = "dry"
    case fanOnly = "fan_only"
    case heating = "heat"
  }

  enum Kind: Equatable, Sendable {
    case airConditioner
    case zone
    case other
  }

  enum OperatingMode: Equatable, Sendable {
    case automatic
    case cooling
    case drying
    case fanOnly
    case heating
    case off
    case active
    case unavailable
  }

  enum PowerState: Equatable, Sendable {
    case poweredOn
    case off
    case unavailable
  }

  enum AdjustmentDirection: Sendable {
    case increase
    case decrease
  }

  let id: String
  let name: String
  let value: Double?
  let opening: HomeAssistantZoneOpening?
  let targetValue: Double?
  let unit: String?
  let powerState: PowerState
  let kind: Kind
  let operatingMode: OperatingMode
  let availableModes: [ClimateMode]
  let icon: String?
  let minimumTargetValue: Double?
  let maximumTargetValue: Double?
  let targetValueStep: Double?
  let floor: HomeAssistantClimateFloor?
  let presetLabels: [HomeAssistantClimatePresetLabel]

  init(
    id: String,
    name: String,
    value: Double?,
    targetValue: Double?,
    unit: String?,
    powerState: PowerState,
    kind: Kind = .other,
    operatingMode: OperatingMode = .active,
    availableModes: [ClimateMode] = [],
    icon: String? = nil,
    minimumTargetValue: Double? = nil,
    maximumTargetValue: Double? = nil,
    targetValueStep: Double? = nil,
    floor: HomeAssistantClimateFloor? = nil,
    presetLabels: [HomeAssistantClimatePresetLabel] = [],
    opening: HomeAssistantZoneOpening? = nil
  ) {
    self.id = id
    self.name = name
    self.opening = opening
    self.value = value
    self.targetValue = targetValue
    self.unit = unit
    self.powerState = powerState
    self.kind = kind
    self.operatingMode = operatingMode
    self.availableModes = availableModes
    self.icon = icon
    self.minimumTargetValue = minimumTargetValue
    self.maximumTargetValue = maximumTargetValue
    self.targetValueStep = targetValueStep
    self.floor = floor
    self.presetLabels = presetLabels
  }

  func replacingClimateState(
    powerState: PowerState,
    operatingMode: OperatingMode
  ) -> Self {
    Self(
      id: id,
      name: name,
      value: value,
      targetValue: targetValue,
      unit: unit,
      powerState: powerState,
      kind: kind,
      operatingMode: operatingMode,
      availableModes: availableModes,
      icon: icon,
      minimumTargetValue: minimumTargetValue,
      maximumTargetValue: maximumTargetValue,
      targetValueStep: targetValueStep,
      floor: floor,
      presetLabels: presetLabels,
      opening: opening
    )
  }

  func replacingTargetValue(_ targetValue: Double) -> Self {
    Self(
      id: id,
      name: name,
      value: value,
      targetValue: targetValue,
      unit: unit,
      powerState: powerState,
      kind: kind,
      operatingMode: operatingMode,
      availableModes: availableModes,
      icon: icon,
      minimumTargetValue: minimumTargetValue,
      maximumTargetValue: maximumTargetValue,
      targetValueStep: targetValueStep,
      floor: floor,
      presetLabels: presetLabels,
      opening: opening
    )
  }

  func replacingOpening(_ opening: HomeAssistantZoneOpening) -> Self {
    Self(
      id: id,
      name: name,
      value: value,
      targetValue: self.targetValue,
      unit: unit,
      powerState: powerState,
      kind: kind,
      operatingMode: operatingMode,
      availableModes: availableModes,
      icon: icon,
      minimumTargetValue: minimumTargetValue,
      maximumTargetValue: maximumTargetValue,
      targetValueStep: targetValueStep,
      floor: floor,
      presetLabels: presetLabels,
      opening: opening
    )
  }

  var isSensorlessZone: Bool {
    kind == .zone && value == nil && targetValue == nil
  }

  /// The reserved `Climate Preset: Exclude` label affects presets, not manual controls.
  var isExcludedFromClimatePresets: Bool {
    presetLabels.contains { $0.name.caseInsensitiveCompare("Exclude") == .orderedSame }
  }

  var adjustmentValue: Double? {
    guard isSensorlessZone else { return targetValue }
    return opening.flatMap { $0.isAvailable ? $0.value : nil }
  }
  var adjustmentUnit: String? { isSensorlessZone ? "%" : unit }
  var adjustmentStep: Double { isSensorlessZone ? 5 : effectiveTargetValueStep }

  func adjustedValue(in direction: AdjustmentDirection) -> Double? {
    guard let value = adjustmentValue else { return nil }
    let step = adjustmentStep
    if isSensorlessZone {
      let nextValue = direction == .increase ? value + step : value - step
      return opening?.canSetValue(nextValue) == true ? nextValue : nil
    }

    let origin = minimumTargetValue ?? 0
    let index = (value - origin) / step
    let nearestIndex = index.rounded()
    // A decimal step can leave an on-grid temperature just above or below its index.
    let alignedIndex = abs(index - nearestIndex) < 0.000_001 ? nearestIndex : index
    let nextIndex =
      direction == .increase ? alignedIndex.rounded(.down) + 1 : alignedIndex.rounded(.up) - 1
    let nextValue = origin.addingProduct(nextIndex, step)
    guard nextValue.isFinite else { return nil }
    let adjustedValue =
      direction == .increase ? min(nextValue, maximumTargetValue ?? nextValue) : nextValue
    guard direction == .increase ? adjustedValue > value : adjustedValue < value,
      canSetTargetValue(adjustedValue)
    else { return nil }
    return adjustedValue
  }

  var effectiveTargetValueStep: Double {
    guard let targetValueStep, targetValueStep.isFinite, targetValueStep > 0 else {
      return unit == "°F" ? 1 : 0.5
    }
    return targetValueStep
  }

  func canSetTargetValue(_ value: Double) -> Bool {
    kind == .zone && targetValue != nil && value.isFinite
      && (minimumTargetValue.map { value >= $0 } ?? true)
      && (maximumTargetValue.map { value <= $0 } ?? true)
  }

  var targetValueFractionLength: Int {
    max(
      Self.fractionLength(of: effectiveTargetValueStep), Self.fractionLength(of: targetValue ?? 0))
  }

  private static func fractionLength(of value: Double) -> Int {
    for fractionLength in 0...6 {
      let scale = pow(10, Double(fractionLength))
      let scaledValue = value * scale
      if abs(scaledValue - scaledValue.rounded()) < 0.000_001 {
        return fractionLength
      }
    }
    return 6
  }
}

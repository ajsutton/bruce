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

  var effectiveTargetValueStep: Double {
    // Celsius zones support half-degree adjustments even when Home Assistant reports whole degrees.
    if kind == .zone, unit == "°C" {
      return 0.5
    }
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
    for fractionLength in 0...6 {
      let scale = pow(10, Double(fractionLength))
      let scaledStep = effectiveTargetValueStep * scale
      if abs(scaledStep - scaledStep.rounded()) < 0.000_001 {
        return fractionLength
      }
    }
    return 6
  }
}

import Foundation

struct BatteryControlCopy {
  private let copy: BruceCopy

  init(mode: BruceMode) {
    copy = BruceCopy(mode: mode)
  }

  var title: String { text("batteryControl.title") }
  var autoExport: String { text("batteryControl.autoExport") }
  var enabled: String { text("batteryControl.enabled") }
  var disabled: String { text("batteryControl.disabled") }
  var inactive: String { text("batteryControl.inactive") }
  var unavailable: String { text("batteryControl.unavailable") }
  var lastKnown: String { text("homeEnergy.lastKnown") }
  var checking: String { text("batteryControl.checking") }
  var setOverride: String { text("batteryControl.setOverride") }
  var cancelOverride: String { text("batteryControl.cancelOverride") }
  var starting: String { text("batteryControl.starting") }
  var cancelling: String { text("batteryControl.cancelling") }
  var updatingExport: String { text("batteryControl.updatingExport") }
  var overrideUnconfirmed: String { text("batteryControl.overrideUnconfirmed") }
  var exportUnconfirmed: String { text("batteryControl.exportUnconfirmed") }
  var sheetTitle: String { text("batteryControl.sheetTitle") }
  var modeTitle: String { text("batteryControl.mode") }
  var duration: String { text("batteryControl.duration") }
  var runFor: String { text("batteryControl.runFor") }
  var custom: String { text("batteryControl.custom") }
  var minutes: String { text("batteryControl.minutes") }
  var powerLimit: String { text("batteryControl.powerLimit") }
  var noLimit: String { text("batteryControl.noLimit") }
  var durationRange: String { text("batteryControl.durationRange") }
  var powerRange: String { text("batteryControl.powerRange") }
  var startOverride: String { text("batteryControl.startOverride") }
  var cancel: String { text("batteryControl.cancel") }

  func mode(_ mode: HomeAssistantBatteryOverrideMode) -> String {
    switch mode {
    case .hold: text("batteryControl.hold")
    case .charge: text("batteryControl.charge")
    case .discharge: text("batteryControl.discharge")
    case .selfConsumption: text("batteryControl.selfConsumption")
    }
  }

  func activeMode(_ mode: HomeAssistantBatteryOverrideMode) -> String {
    switch mode {
    case .hold: text("batteryControl.holding")
    case .charge: text("batteryControl.charging")
    case .discharge: text("batteryControl.discharging")
    case .selfConsumption: text("batteryControl.selfConsumption")
    }
  }

  func explanation(_ mode: HomeAssistantBatteryOverrideMode) -> String {
    switch mode {
    case .hold: text("batteryControl.holdExplanation")
    case .charge: text("batteryControl.chargeExplanation")
    case .discharge: text("batteryControl.dischargeExplanation")
    case .selfConsumption: text("batteryControl.selfConsumptionExplanation")
    }
  }

  func source(_ source: HomeAssistantBatteryControlSnapshot.Source) -> String {
    switch source {
    case .overnightEVCharging: text("batteryControl.sourceEV")
    case .amberExport: text("batteryControl.sourceAmber")
    }
  }

  func remaining(until end: Date, at now: Date) -> String {
    let minutes = max(1, ceil(end.timeIntervalSince(now) / 60))
    return text("batteryControl.remaining")
      .replacingOccurrences(of: "%1$@", with: durationText(minutes: Int(minutes)))
      .replacingOccurrences(of: "%2$@", with: endTime(end, at: now))
  }

  func resumes(at end: Date, now: Date) -> String {
    text("batteryControl.resumes").replacingOccurrences(of: "%@", with: endTime(end, at: now))
  }

  func durationText(minutes: Int) -> String {
    let formatter = DateComponentsFormatter()
    formatter.allowedUnits = [.hour, .minute]
    formatter.unitsStyle = .short
    return formatter.string(from: TimeInterval(minutes) * 60) ?? String(minutes)
  }

  private func endTime(_ end: Date, at now: Date) -> String {
    end.formatted(
      date: Calendar.current.isDate(end, inSameDayAs: now) ? .omitted : .abbreviated,
      time: .shortened)
  }

  private func text(_ key: String.LocalizationValue) -> String {
    copy.text(.localized(key))
  }
}

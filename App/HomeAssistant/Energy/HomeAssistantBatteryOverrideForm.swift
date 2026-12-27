import SwiftUI

struct HomeAssistantBatteryOverrideForm: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ObservedObject var store: HomeAssistantBatteryControlStore
  let mode: BruceMode
  @State private var overrideMode = HomeAssistantBatteryOverrideMode.hold
  @State private var selectedDuration = 60
  @State private var customDuration = "60"
  @State private var powerLimitText = ""

  private var copy: BatteryControlCopy { BatteryControlCopy(mode: mode) }
  private var minutes: Int { selectedDuration == 0 ? Int(customDuration) ?? 0 : selectedDuration }
  private var powerLimit: Double? {
    let separator = Locale.current.decimalSeparator ?? "."
    return Double(powerLimitText.replacingOccurrences(of: separator, with: "."))
  }
  private var isPowerLimitValid: Bool {
    if !supportsPowerLimit || powerLimitText.isEmpty { return true }
    guard let powerLimit else { return false }
    return powerLimit.isFinite && (0.1...100).contains(powerLimit)
  }
  private var supportsPowerLimit: Bool { overrideMode == .charge || overrideMode == .discharge }
  private var command: HomeAssistantBatteryControlCommand {
    .start(mode: overrideMode, minutes: minutes, powerLimit: supportsPowerLimit ? powerLimit : nil)
  }

  var body: some View {
    NavigationStack {
      TimelineView(.periodic(from: .now, by: 15)) { _ in
        let now = Date.now
        Form {
          if dynamicTypeSize.isAccessibilitySize {
            Text(copy.sheetTitle)
              .font(.title2.weight(.semibold))
              .fixedSize(horizontal: false, vertical: true)
              .listRowBackground(Color.clear)
              .accessibilityAddTraits(.isHeader)
          }
          Section {
            Picker(copy.modeTitle, selection: $overrideMode) {
              ForEach(HomeAssistantBatteryOverrideMode.allCases, id: \.self) { option in
                Text(copy.mode(option)).fixedSize(horizontal: false, vertical: true).tag(option)
              }
            }
            #if os(iOS)
              .pickerStyle(.inline)
              .labelsHidden()
            #endif
          } header: {
            #if os(iOS)
              Text(copy.modeTitle)
            #endif
          }
          Section {
            Picker(copy.runFor, selection: $selectedDuration) {
              ForEach([15, 30, 60, 120, 240, 480, 1440], id: \.self) { duration in
                Text(copy.durationText(minutes: duration)).tag(duration)
              }
              Text(copy.custom).tag(0)
            }
            if selectedDuration == 0 {
              TextField(copy.minutes, text: $customDuration)
                #if os(iOS)
                  .keyboardType(.numberPad)
                #endif
            }
          } header: {
            Text(copy.duration)
          } footer: {
            if selectedDuration == 0 {
              Text(copy.durationRange)
                .foregroundStyle((1...1440).contains(minutes) ? Color.secondary : Color.red)
            }
          }
          if supportsPowerLimit {
            Section {
              TextField(
                copy.powerLimit, text: $powerLimitText, prompt: Text(copy.noLimit)
              )
              #if os(iOS)
                .keyboardType(.decimalPad)
              #endif
            } footer: {
              Text(copy.powerRange).foregroundStyle(isPowerLimitValid ? Color.secondary : Color.red)
            }
          }
          Section {
            Button {
              if isPowerLimitValid, store.send(command) { dismiss() }
            } label: {
              Text(copy.startOverride).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!isPowerLimitValid || !store.canSend(command, at: now))
          } header: {
            VStack(alignment: .leading, spacing: 4) {
              Text(copy.explanation(overrideMode))
              if (1...1440).contains(minutes) {
                Text(
                  copy.resumes(
                    at: now.addingTimeInterval(Double(minutes) * 60), now: now))
              }
            }
            .fixedSize(horizontal: false, vertical: true)
            .textCase(nil)
          }
        }
        .formStyle(.grouped)
      }
      .navigationTitle(dynamicTypeSize.isAccessibilitySize ? "" : copy.sheetTitle)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(copy.cancel) { dismiss() }
        }
      }
    }
    #if os(macOS)
      .frame(minWidth: 420, minHeight: 370)
    #endif
    .tint(mode.accentColor)
    .preferredColorScheme(mode.isFullBruce ? .dark : nil)
  }
}

#Preview("Set battery override") {
  HomeAssistantBatteryOverrideForm(
    store: DemoBatteryControl(withOverride: false).makeStore(), mode: .standard)
}

import SwiftUI

struct ClimatePresetRow: View {
  let presets: [HomeAssistantClimatePreset]
  let selectedPresetID: HomeAssistantClimatePreset.Identifier?
  let isEnabled: Bool
  let style: AirConditionerCardStyle
  let apply: (HomeAssistantClimatePreset) -> Void

  private var copy: TemperatureCopy {
    TemperatureCopy(mode: style.mode)
  }

  var body: some View {
    if !presets.isEmpty {
      Divider()
        .overlay(style.dividerColor)
        .padding(.top, 16)
        .padding(.bottom, 12)

      ScrollView(.horizontal) {
        HStack(spacing: 8) {
          ForEach(presets) { preset in
            ClimatePresetButton(
              name: name(for: preset),
              isSelected: selectedPresetID == preset.id,
              isEnabled: isEnabled,
              tint: style.presetTint,
              selectedForegroundColor: style.selectedPresetForeground,
              accessibilityLabel: accessibilityLabel(for: preset)
            ) {
              apply(preset)
            }
          }
        }
      }
      .scrollIndicators(.hidden)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier(BruceAccessibilityIdentifier.climatePresetRow)
      .modifier(BrucePanelSwipeExclusionModifier())
    }
  }

  private func name(for preset: HomeAssistantClimatePreset) -> String {
    switch preset.id {
    case .all:
      copy.all
    case .label, .floor:
      preset.name
    case .none:
      copy.none
    }
  }

  private func accessibilityLabel(for preset: HomeAssistantClimatePreset) -> String {
    switch preset.id {
    case .all:
      copy.allClimateZones
    case .label, .floor:
      copy.climatePreset(named: preset.name)
    case .none:
      copy.noClimateZones
    }
  }
}

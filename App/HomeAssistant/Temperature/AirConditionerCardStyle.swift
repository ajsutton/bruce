import SwiftUI

struct AirConditionerCardStyle {
  let reading: HomeAssistantTemperatureReading
  let mode: BruceMode
  let colorScheme: ColorScheme

  private var isPoweredOn: Bool { reading.powerState == .poweredOn }

  private var temperatureStyle: TemperatureCardStyle {
    TemperatureCardStyle(reading: reading, mode: mode)
  }

  var primaryForeground: AnyShapeStyle {
    if isPoweredOn { return temperatureStyle.primaryForeground }
    if mode.isFullBruce {
      return AnyShapeStyle(Color.white)
    }
    return colorScheme == .dark
      ? AnyShapeStyle(.primary)
      : AnyShapeStyle(mode.foregroundColor)
  }

  var secondaryForeground: AnyShapeStyle {
    if isPoweredOn { return temperatureStyle.secondaryForeground }
    return mode.isFullBruce
      ? AnyShapeStyle(Color.white.opacity(0.76))
      : AnyShapeStyle(.secondary)
  }

  var accentForeground: Color {
    isPoweredOn ? temperatureStyle.emphasizedForeground : mode.accentColor
  }

  var iconForeground: Color {
    if isPoweredOn { return temperatureStyle.iconForeground }
    if mode.isFullBruce {
      return mode.backgroundColor
    }
    return colorScheme == .dark ? mode.backgroundColor : mode.foregroundColor
  }

  var iconBackground: Color {
    if isPoweredOn { return temperatureStyle.iconBackground }
    if mode.isFullBruce {
      return mode.accentColor
    }
    return colorScheme == .dark
      ? mode.foregroundColor.opacity(0.72)
      : Color.white.opacity(0.82)
  }

  var cardBackground: AnyShapeStyle {
    if isPoweredOn { return temperatureStyle.cardBackground }
    return mode.isFullBruce
      ? AnyShapeStyle(Color(red: 0.00, green: 0.25, blue: 0.18))
      : AnyShapeStyle(.background)
  }

  var cardTint: AnyShapeStyle {
    if isPoweredOn { return AnyShapeStyle(Color.clear) }
    if mode.isFullBruce {
      return AnyShapeStyle(
        LinearGradient(
          colors: [Color.white.opacity(0.06), .clear],
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
      )
    }
    return AnyShapeStyle(
      LinearGradient(
        colors: [
          mode.backgroundColor.opacity(colorScheme == .dark ? 0.12 : 0.72),
          .clear,
        ],
        startPoint: .leading,
        endPoint: .trailing
      )
    )
  }

  var borderColor: Color {
    if isPoweredOn { return temperatureStyle.cardBorder }
    if mode.isFullBruce {
      return mode.accentColor.opacity(0.28)
    }
    return colorScheme == .dark
      ? Color.white.opacity(0.08)
      : mode.foregroundColor.opacity(0.08)
  }

  var dividerColor: Color { temperatureStyle.dividerColor }

  var presetTint: Color {
    if isPoweredOn { return temperatureStyle.controlTint }
    if mode.isFullBruce { return mode.accentColor }
    return colorScheme == .dark
      ? Color(red: 0.48, green: 0.86, blue: 0.77)
      : mode.foregroundColor
  }

  var selectedPresetForeground: Color {
    if isPoweredOn { return mode.foregroundColor }
    if mode.isFullBruce { return mode.backgroundColor }
    return colorScheme == .dark ? mode.foregroundColor : .white
  }
}

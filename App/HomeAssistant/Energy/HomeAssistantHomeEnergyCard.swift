import SwiftUI

struct HomeAssistantHomeEnergyCard: View {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @ScaledMetric(relativeTo: .title3) private var metricIconWidth = 28
  @State private var availableWidth: CGFloat = 0
  @ObservedObject var store: HomeAssistantHomeEnergyStore
  let mode: BruceMode
  var showsConnectionProblems = true
  let manageConnection: () -> Void
  let requestRefresh: () -> Void

  private var copy: HomeEnergyCopy {
    HomeEnergyCopy(mode: mode)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .firstTextBaseline) {
        Text(copy.energyNow)
          .font(.headline)
          .foregroundStyle(primaryForeground)
        if !store.isLive, store.snapshot.hasReadings {
          Spacer()
          Text(copy.lastKnown)
            .font(.caption.weight(.medium))
            .foregroundStyle(secondaryForeground)
        }
      }

      if let problem = store.problem,
        showsConnectionProblems || problem.isFeatureSpecific
      {
        problemView(problem)
      }

      if dynamicTypeSize.isAccessibilitySize {
        VStack(spacing: 12) {
          metricViews
        }
      } else {
        LazyVGrid(
          columns: metricColumns,
          spacing: 12
        ) {
          metricViews
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .background(cardBackground, in: RoundedRectangle(cornerRadius: 20))
    .overlay {
      RoundedRectangle(cornerRadius: 20)
        .stroke(borderColor, lineWidth: 1)
    }
    .shadow(
      color: .black.opacity(mode.isFullBruce ? 0.2 : 0.1),
      radius: 10,
      y: 4
    )
    .onGeometryChange(for: CGFloat.self) { geometry in
      geometry.size.width
    } action: { width in
      availableWidth = width
    }
  }

  private var metricColumns: [GridItem] {
    let count = horizontalSizeClass == .compact || availableWidth < 1_000 ? 2 : 4
    return Array(
      repeating: GridItem(.flexible(), spacing: 12, alignment: .top),
      count: count
    )
  }

  private func problemView(
    _ problem: HomeAssistantHomeEnergyStore.Problem
  ) -> some View {
    HStack(alignment: .center, spacing: 12) {
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Image(systemName: "exclamationmark.triangle.fill")
          .foregroundStyle(.red)
          .accessibilityHidden(true)
        Text(copy.problem(problem))
          .font(.footnote)
          .foregroundStyle(primaryForeground)
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      if problem.offersRecoveryAction {
        Button(
          problem.needsConnectionManagement ? copy.manage : copy.refresh,
          action: problem.needsConnectionManagement ? manageConnection : requestRefresh
        )
        .frame(minHeight: 44)
      }
    }
    .accessibilityElement(children: .contain)
  }

  @ViewBuilder
  private var metricViews: some View {
    metric(
      .pv(kilowatts: store.snapshot.pvPowerKilowatts, mode: mode)
    )
    metric(
      .battery(
        stateOfCharge: store.snapshot.batteryStateOfCharge,
        powerKilowatts: store.snapshot.batteryPowerKilowatts,
        mode: mode
      )
    )
    metric(
      .consumption(kilowatts: store.snapshot.homeConsumptionKilowatts, mode: mode)
    )
    metric(
      .grid(kilowatts: store.snapshot.gridPowerKilowatts, mode: mode),
      showsGridExportStatus: true
    )
    metric(
      .generalPrice(
        dollarsPerKilowattHour:
          store.snapshot.generalPriceDollarsPerKilowattHour,
        mode: mode
      )
    )
    metric(
      .feedInPrice(
        dollarsPerKilowattHour:
          store.snapshot.feedInPriceDollarsPerKilowattHour,
        mode: mode
      )
    )
    metric(
      .costLast24Hours(
        dollars: store.snapshot.importCostLast24HoursDollars,
        status: store.snapshot.importCostLast24HoursStatus,
        mode: mode
      )
    )
    metric(
      .feedInEarningsLast24Hours(
        dollars: store.snapshot.feedInEarningsLast24HoursDollars,
        status: store.snapshot.feedInEarningsLast24HoursStatus,
        mode: mode
      )
    )
  }

  private func metric(
    _ presentation: HomeEnergyMetricPresentation,
    showsGridExportStatus: Bool = false
  ) -> some View {
    let exportDisabled = showsGridExportStatus && store.snapshot.isGridExportDisabled
    return HStack(spacing: presentation.supplementaryReading == nil ? 12 : 8) {
      Image(systemName: presentation.icon)
        .font(.title3)
        .foregroundStyle(metricColor(presentation.color))
        .frame(width: metricIconWidth)
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 2) {
        HStack(alignment: .top, spacing: 4) {
          Text(presentation.title)
            .font(.caption)
            .foregroundStyle(secondaryForeground)
          if showsGridExportStatus {
            Spacer(minLength: 0)
            gridExportStatusBadge(isDisabled: exportDisabled)
          }
        }
        metricValue(presentation)
        if let statusText = presentation.statusText {
          Text(statusText)
            .font(.caption2.weight(.medium))
            .foregroundStyle(secondaryForeground)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(12)
    .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
    .background(metricBackground, in: RoundedRectangle(cornerRadius: 14))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(presentation.accessibilityLabel)
    .accessibilityValue(accessibilityValue(for: presentation, exportDisabled: exportDisabled))
  }

  private func accessibilityValue(
    for presentation: HomeEnergyMetricPresentation,
    exportDisabled: Bool
  ) -> String {
    let value =
      exportDisabled
      ? "\(presentation.accessibilityValue), \(copy.gridExportDisabled)"
      : presentation.accessibilityValue
    if presentation.isUpdating {
      return presentation.value == copy.updating
        ? copy.updating
        : copy.updating(lastKnown: presentation.value)
    }
    if presentation.updateFailed {
      return presentation.value == copy.rollingTotalsLoadFailed
        ? copy.rollingTotalsLoadFailed
        : copy.rollingTotalsUpdateFailed(lastKnown: presentation.value)
    }
    if store.showsProgress || store.isRefreshing {
      return value == copy.unavailable
        ? "\(copy.updating). \(copy.unavailable)"
        : copy.updating(lastKnown: value)
    }
    if store.isLive {
      return value
    }
    if value == copy.unavailable {
      return copy.unavailable
    }
    return store.snapshot.hasReadings
      ? copy.lastKnown(value)
      : copy.unavailable
  }

  private func metricColor(_ color: Color) -> Color {
    store.isLive || store.isRefreshing ? color : .secondary
  }

  private var primaryForeground: AnyShapeStyle {
    mode.isFullBruce ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary)
  }

  private var secondaryForeground: AnyShapeStyle {
    mode.isFullBruce
      ? AnyShapeStyle(Color.white.opacity(0.76))
      : AnyShapeStyle(.secondary)
  }

  private var metricBackground: Color {
    mode.isFullBruce
      ? Color.white.opacity(0.08)
      : mode.foregroundColor.opacity(colorScheme == .dark ? 0.12 : 0.05)
  }

  private var cardBackground: AnyShapeStyle {
    mode.isFullBruce
      ? AnyShapeStyle(Color(red: 0.00, green: 0.25, blue: 0.18))
      : AnyShapeStyle(.background)
  }

  private var borderColor: Color {
    if mode.isFullBruce {
      return mode.accentColor.opacity(0.28)
    }
    return colorScheme == .dark
      ? Color.white.opacity(0.08)
      : mode.foregroundColor.opacity(0.08)
  }
}

extension HomeAssistantHomeEnergyCard {
  fileprivate func gridExportStatusBadge(isDisabled: Bool) -> some View {
    HStack(spacing: 2) {
      Image(systemName: "arrow.up.right")
      Image(systemName: "xmark")
    }
    .font(.caption.weight(.semibold))
    .foregroundStyle(gridExportStatusColor)
    .help(store.isLive ? copy.gridExportDisabled : copy.lastKnown(copy.gridExportDisabled))
    .opacity(isDisabled ? 1 : 0)
    .allowsHitTesting(isDisabled)
    .accessibilityHidden(true)
  }

  fileprivate var gridExportStatusColor: AnyShapeStyle {
    guard store.isLive else { return secondaryForeground }
    return colorScheme == .dark || mode.isFullBruce
      ? AnyShapeStyle(Color.orange)
      : AnyShapeStyle(Color(red: 0.65, green: 0.30, blue: 0.05))
  }

  @ViewBuilder
  fileprivate func metricValue(_ presentation: HomeEnergyMetricPresentation) -> some View {
    let primaryValue = Text(presentation.value)
      .font(.title3.weight(.semibold))
      .foregroundStyle(primaryForeground)
    if let reading = presentation.supplementaryReading {
      let powerValue = Text(reading.value)
        .monospacedDigit()
        .foregroundStyle(readingColor(reading.color))
      ViewThatFits(in: .horizontal) {
        batteryValueRow(primaryValue, powerValue: powerValue, powerFont: .title3.weight(.semibold))
        batteryValueRow(primaryValue, powerValue: powerValue, powerFont: .caption.weight(.semibold))
        if dynamicTypeSize <= .large {
          HStack(alignment: .firstTextBaseline, spacing: 4) {
            primaryValue
              .lineLimit(1)
              .minimumScaleFactor(0.75)
            powerValue
              .font(.caption.weight(.semibold))
              .lineLimit(1)
              .minimumScaleFactor(0.75)
              .frame(maxWidth: .infinity, alignment: .trailing)
          }
        } else {
          VStack(alignment: .leading, spacing: 2) {
            primaryValue
            powerValue
              .font(.title3.weight(.semibold))
              .frame(maxWidth: .infinity, alignment: .trailing)
          }
        }
      }
    } else {
      primaryValue
    }
  }

  fileprivate func batteryValueRow(
    _ primaryValue: some View,
    powerValue: some View,
    powerFont: Font
  ) -> some View {
    ZStack(alignment: .leading) {
      // Reserve a full percentage and two-digit signed rate so live readings keep a stable font.
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        Text(HomeEnergyMetricPresentation.formattedBatteryPercentage(100))
          .font(.title3.weight(.semibold))
        ZStack {
          Text(HomeEnergyMetricPresentation.formattedBatteryChargePower(88.8))
          Text(HomeEnergyMetricPresentation.formattedBatteryChargePower(-88.8))
        }
        .font(powerFont)
        .monospacedDigit()
      }
      .fixedSize(horizontal: true, vertical: false)
      .hidden()
      .accessibilityHidden(true)

      HStack(alignment: .firstTextBaseline, spacing: 4) {
        primaryValue.fixedSize(horizontal: true, vertical: false)
        powerValue
          .font(powerFont)
          .fixedSize(horizontal: true, vertical: false)
          .frame(maxWidth: .infinity, alignment: .trailing)
      }
    }
  }

  fileprivate func readingColor(_ color: Color) -> AnyShapeStyle {
    guard store.isLive || store.isRefreshing else { return secondaryForeground }
    let darkSurface = colorScheme == .dark || mode.isFullBruce
    switch color {
    case .green:
      return AnyShapeStyle(
        darkSurface
          ? Color(red: 0.46, green: 0.90, blue: 0.54)
          : Color(red: 0.08, green: 0.42, blue: 0.18))
    case .red:
      return AnyShapeStyle(
        darkSurface
          ? Color(red: 1, green: 0.65, blue: 0.65)
          : Color(red: 0.70, green: 0.12, blue: 0.10))
    default:
      return secondaryForeground
    }
  }
}

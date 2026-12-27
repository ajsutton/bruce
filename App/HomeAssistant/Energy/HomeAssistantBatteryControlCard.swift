import SwiftUI

struct HomeAssistantBatteryControlCard: View {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .body) private var wideMinimumWidth = 900.0
  @ScaledMetric(relativeTo: .body) private var inlineMinimumWidth = 600.0
  @ObservedObject var store: HomeAssistantBatteryControlStore
  let mode: BruceMode
  @State private var showsOverrideForm = false
  @State private var showsExportProgress = false
  @State private var layout = BatteryControlLayout.stacked

  private var copy: BatteryControlCopy { BatteryControlCopy(mode: mode) }

  var body: some View {
    if store.snapshot.isPresent {
      TimelineView(.periodic(from: .now, by: 15)) { _ in
        card(now: .now)
      }
      .task(id: isChangingExport) {
        showsExportProgress = false
        guard isChangingExport else { return }
        do {
          try await Task.sleep(for: .milliseconds(500))
          showsExportProgress = true
        } catch {
          return
        }
      }
      .sheet(isPresented: $showsOverrideForm) {
        HomeAssistantBatteryOverrideForm(store: store, mode: mode)
      }
    }
  }

  @ViewBuilder
  private func overrideContent(now: Date, placesActionInline: Bool) -> some View {
    switch store.snapshot.overrideState {
    case .active(let active):
      overrideStatus(active: active, now: now)
      Button(role: .destructive) {
        store.send(.cancel(active))
      } label: {
        Text(isCancellingOverride ? copy.cancelling : copy.cancelOverride)
          .foregroundStyle(.red)
      }
      .buttonStyle(
        BatteryOverrideActionStyle(fillsWidth: !placesActionInline)
      )
      .fixedSize(horizontal: false, vertical: true)
      .disabled(!store.canSend(.cancel(active), at: now))
    case .inactive:
      statusRow(symbol: "battery.75percent", color: .secondary) {
        VStack(alignment: .leading, spacing: 3) {
          Text(copy.inactive).font(.subheadline.weight(.semibold))
          if let status = overrideDetail(now: now) {
            Text(status).font(.caption).foregroundStyle(secondaryForeground)
          }
        }
      }
      Button {
        showsOverrideForm = true
      } label: {
        Text(isStartingOverride ? copy.starting : copy.setOverride)
          .foregroundStyle(mode.accentColor)
      }
      .buttonStyle(
        BatteryOverrideActionStyle(fillsWidth: !placesActionInline)
      )
      .fixedSize(horizontal: false, vertical: true)
      .disabled(!store.canSend(.start(mode: .hold, minutes: 60, powerLimit: nil), at: now))
    case .unavailable:
      Label(copy.unavailable, systemImage: "battery.0percent")
        .font(.subheadline)
        .foregroundStyle(secondaryForeground)
    case .absent:
      EmptyView()
    }
  }

  private func overrideStatus(active: HomeAssistantBatteryControlSnapshot.ActiveOverride, now: Date)
    -> some View
  {
    statusRow(symbol: "battery.75percent", color: .orange) {
      VStack(alignment: .leading, spacing: 3) {
        Text(copy.activeMode(active.mode)).font(.subheadline.weight(.semibold))
        if let status = overrideDetail(now: now) {
          Text(status).font(.caption).foregroundStyle(secondaryForeground)
        }
        if active.endsAt > now {
          Text(copy.remaining(until: active.endsAt, at: now))
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(secondaryForeground)
        }
        if let source = active.source, store.isLive, store.snapshot.hasFreshOverride(at: now) {
          Text(copy.source(source)).font(.caption.weight(.medium))
        }
      }
    }
    .accessibilityElement(children: .combine)
  }

  private func overrideDetail(now: Date) -> String? {
    if !store.isLive { return copy.lastKnown }
    if !store.snapshot.hasFreshOverride(at: now) { return copy.checking }
    return nil
  }

  private var isStartingOverride: Bool {
    if case .start = store.pending { return true }
    return false
  }

  private var isCancellingOverride: Bool {
    if case .cancel = store.pending { return true }
    return false
  }

  private var isChangingExport: Bool {
    if case .setAutoExport = store.pending { return true }
    return false
  }

  @ViewBuilder
  private func statusRow<Content: View>(
    symbol: String, color: Color, @ViewBuilder content: () -> Content
  ) -> some View {
    if dynamicTypeSize.isAccessibilitySize {
      content().fixedSize(horizontal: false, vertical: true)
    } else {
      HStack(spacing: 12) {
        statusIcon(symbol, color: color)
        content().fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  @ViewBuilder
  private func autoExportContent(now: Date, usesCompactLayout: Bool) -> some View {
    if let enabled = store.snapshot.autoExport.value {
      let displayed = store.displayedAutoExport ?? enabled
      let layout =
        dynamicTypeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        : AnyLayout(HStackLayout(spacing: 12))
      layout {
        if !dynamicTypeSize.isAccessibilitySize {
          statusIcon("arrow.up.right", color: displayed ? .green : .secondary)
        }
        VStack(alignment: .leading, spacing: 3) {
          Text(copy.autoExport).font(.subheadline.weight(.semibold))
          if !store.isLive {
            Text(copy.lastKnown).font(.caption).foregroundStyle(secondaryForeground)
          }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityHidden(true)
        .frame(maxWidth: usesCompactLayout ? nil : .infinity, alignment: .leading)
        HStack(spacing: 6) {
          ZStack {
            if showsExportProgress && isChangingExport {
              ProgressView().controlSize(.small).accessibilityHidden(true)
            }
          }
          .frame(width: 16, height: 16)
          Toggle(
            copy.autoExport,
            isOn: Binding(
              get: { displayed },
              set: { store.send(.setAutoExport($0)) }
            )
          )
          .labelsHidden()
          .toggleStyle(.switch)
          .disabled(!store.canSend(.setAutoExport(!enabled), at: now))
          .accessibilityValue(exportAccessibilityValue(displayed: displayed))
          .frame(minHeight: 44)
        }
      }
    } else {
      statusRow(symbol: "arrow.up.right", color: .secondary) {
        VStack(alignment: .leading, spacing: 3) {
          Text(copy.autoExport).font(.subheadline.weight(.semibold))
          Text(copy.unavailable).font(.caption).foregroundStyle(secondaryForeground)
        }
      }
    }
  }

  private func exportAccessibilityValue(displayed: Bool) -> String {
    let value = displayed ? copy.enabled : copy.disabled
    if isChangingExport { return "\(value). \(copy.updatingExport)" }
    if !store.isLive { return "\(value). \(copy.lastKnown)" }
    return value
  }

  private func problemView(_ message: String) -> some View {
    Label(message, systemImage: "exclamationmark.triangle.fill")
      .font(.footnote)
      .foregroundStyle(.red)
      .accessibilityElement(children: .combine)
  }

  private func statusIcon(_ symbol: String, color: Color) -> some View {
    Image(systemName: symbol)
      .font(.title3.weight(.medium))
      .foregroundStyle(color)
      .frame(width: 38, height: 38)
      .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
      .accessibilityHidden(true)
  }

  private var cardBackground: AnyShapeStyle {
    mode.isFullBruce
      ? AnyShapeStyle(Color(red: 0.00, green: 0.25, blue: 0.18))
      : AnyShapeStyle(.background)
  }

  private var secondaryForeground: AnyShapeStyle {
    mode.isFullBruce ? AnyShapeStyle(Color.white.opacity(0.76)) : AnyShapeStyle(.secondary)
  }

  private var borderColor: Color {
    if mode.isFullBruce { return mode.accentColor.opacity(0.28) }
    return colorScheme == .dark ? Color.white.opacity(0.08) : mode.foregroundColor.opacity(0.08)
  }
}

extension HomeAssistantBatteryControlCard {
  private var usesWideLayout: Bool {
    layout == .wide && !dynamicTypeSize.isAccessibilitySize
  }

  private var usesInlineAction: Bool {
    layout != .stacked && !dynamicTypeSize.isAccessibilitySize
  }

  private func card(now: Date) -> some View {
    let wideWidth = wideMinimumWidth
    let inlineWidth = inlineMinimumWidth
    return VStack(alignment: .leading, spacing: 14) {
      Text(copy.title)
        .font(.headline)
        .fixedSize(horizontal: false, vertical: true)
      controls(now: now)
    }
    .foregroundStyle(mode.isFullBruce ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .background(cardBackground, in: RoundedRectangle(cornerRadius: 20))
    .overlay { RoundedRectangle(cornerRadius: 20).stroke(borderColor, lineWidth: 1) }
    .shadow(color: .black.opacity(mode.isFullBruce ? 0.2 : 0.1), radius: 10, y: 4)
    .onGeometryChange(for: BatteryControlLayout.self) { geometry in
      let width = geometry.size.width
      if width >= wideWidth { return .wide }
      if width >= inlineWidth { return .inlineAction }
      return .stacked
    } action: {
      layout = $0
    }
  }

  @ViewBuilder
  private func controls(now: Date) -> some View {
    let hasOverride = store.snapshot.overrideState != .absent
    let hasAutoExport = store.snapshot.autoExport != .absent
    if usesWideLayout, hasOverride, hasAutoExport {
      HStack(alignment: .center, spacing: 24) {
        overrideSection(now: now, placesActionInline: true)
          .frame(maxWidth: .infinity, alignment: .leading)
        Divider()
        autoExportSection(now: now, usesCompactLayout: true)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .fixedSize(horizontal: false, vertical: true)
    } else {
      VStack(alignment: .leading, spacing: 14) {
        if hasOverride { overrideSection(now: now, placesActionInline: usesInlineAction) }
        if hasOverride, hasAutoExport { Divider() }
        if hasAutoExport { autoExportSection(now: now, usesCompactLayout: usesInlineAction) }
      }
    }
  }

  private func overrideSection(now: Date, placesActionInline: Bool) -> some View {
    let layout =
      placesActionInline
      ? AnyLayout(HStackLayout(alignment: .center, spacing: 16))
      : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
    return VStack(alignment: .leading, spacing: 8) {
      layout {
        overrideContent(now: now, placesActionInline: placesActionInline)
      }
      if store.overrideChangeUnconfirmed { problemView(copy.overrideUnconfirmed) }
    }
  }

  private func autoExportSection(now: Date, usesCompactLayout: Bool) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      autoExportContent(now: now, usesCompactLayout: usesCompactLayout)
      if store.autoExportChangeUnconfirmed { problemView(copy.exportUnconfirmed) }
    }
  }
}

private enum BatteryControlLayout: Equatable, Sendable {
  case stacked
  case inlineAction
  case wide
}

private struct BatteryOverrideActionStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled
  let fillsWidth: Bool

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.body.weight(.semibold))
      .multilineTextAlignment(.center)
      .lineLimit(nil)
      .frame(maxWidth: fillsWidth ? .infinity : nil)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 12)
      .padding(.vertical, 12)
      .frame(minHeight: 44)
      .background(
        Color.primary.opacity(configuration.isPressed ? 0.12 : 0.06),
        in: RoundedRectangle(cornerRadius: 12)
      )
      .opacity(isEnabled ? 1 : 0.5)
      .contentShape(RoundedRectangle(cornerRadius: 12))
  }
}

#Preview("Active override") {
  ScrollView {
    HomeAssistantBatteryControlCard(store: DemoBatteryControl().makeStore(), mode: .standard)
      .padding()
  }
  .frame(maxWidth: 390)
  .tint(BruceMode.standard.accentColor)
}

#Preview("No active override") {
  ScrollView {
    HomeAssistantBatteryControlCard(
      store: DemoBatteryControl(withOverride: false).makeStore(), mode: .standard
    )
    .padding()
  }
  .frame(maxWidth: 390)
  .tint(BruceMode.standard.accentColor)
}

#if os(macOS)
  #Preview("Medium battery controls") {
    ScrollView {
      HomeAssistantBatteryControlCard(store: DemoBatteryControl().makeStore(), mode: .standard)
        .padding()
    }
    .frame(width: 740, height: 250)
    .tint(BruceMode.standard.accentColor)
  }

  #Preview("Wide battery controls") {
    ScrollView {
      HomeAssistantBatteryControlCard(store: DemoBatteryControl().makeStore(), mode: .standard)
        .padding()
    }
    .frame(width: 1200, height: 240)
    .tint(BruceMode.standard.accentColor)
  }
#endif

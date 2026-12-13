#if os(iOS)
  import SwiftUI
  import WidgetKit

  struct AgentCallWidget: Widget {
    var body: some WidgetConfiguration {
      StaticConfiguration(
        kind: AgentCallWidgetRoute.kind,
        provider: AgentCallWidgetProvider()
      ) { entry in
        AgentCallWidgetView(mode: entry.mode)
          .containerBackground(entry.mode.backgroundColor, for: .widget)
          .widgetURL(AgentCallWidgetRoute.url())
      }
      .configurationDisplayName(LocalizedStringKey("widget.agentCallGalleryName"))
      .description(LocalizedStringKey("widget.agentCallGalleryDescription"))
      .supportedFamilies([.systemSmall])
      .disfavoredLocations(disfavoredLocations, for: [.systemSmall])
    }

    private var disfavoredLocations: [WidgetLocation] {
      if #available(iOS 26.4, *) { [] } else { [.carPlay] }
    }
  }

  private struct AgentCallWidgetView: View {
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    let mode: BruceMode

    var body: some View {
      VStack(spacing: 8) {
        Image(systemName: "phone.fill")
          .font(.title2.weight(.semibold))
          .widgetAccentable()
          .accessibilityHidden(true)
        Text(BruceCopy(mode: mode).text(.localized("widget.agentCallTitle")))
          .font(.title3.weight(.semibold))
          .multilineTextAlignment(.center)
          .minimumScaleFactor(0.75)
      }
      .foregroundStyle(showsBackground ? mode.foregroundColor : .primary)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  private struct AgentCallWidgetProvider: TimelineProvider {
    struct Entry: TimelineEntry {
      let date: Date
      let mode: BruceMode
    }

    func placeholder(in context: Context) -> Entry {
      Entry(date: .now, mode: .standard)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (Entry) -> Void) {
      completion(context.isPreview ? placeholder(in: context) : currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<Entry>) -> Void)
    {
      completion(Timeline(entries: [currentEntry()], policy: .never))
    }

    private func currentEntry() -> Entry {
      let isFullBruce = BruceSharedContainer.defaults()?.bool(forKey: BruceMode.storageKey) ?? false
      return Entry(date: .now, mode: isFullBruce ? .full : .standard)
    }
  }

  #Preview(as: .systemSmall) {
    AgentCallWidget()
  } timeline: {
    AgentCallWidgetProvider.Entry(date: .now, mode: .standard)
    AgentCallWidgetProvider.Entry(date: .now, mode: .full)
  }
#endif

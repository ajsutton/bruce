#if os(iOS)
  import SwiftUI
  import WidgetKit

  struct AgentCallWidget: Widget {
    var body: some WidgetConfiguration {
      StaticConfiguration(
        kind: AgentCallWidgetRoute.kind,
        provider: AgentCallWidgetProvider()
      ) { entry in
        AgentCallWidgetView(mode: entry.mode, roster: entry.roster)
          .containerBackground(entry.mode.backgroundColor, for: .widget)
          .widgetURL(AgentCallWidgetRoute.url())
      }
      .configurationDisplayName(LocalizedStringKey("widget.agentCallGalleryName"))
      .description(LocalizedStringKey("widget.agentCallGalleryDescription"))
      .supportedFamilies([.systemSmall])
      .disfavoredLocations(disfavoredLocations, for: [.systemSmall])
      .contentMarginsDisabled()
    }

    private var disfavoredLocations: [WidgetLocation] {
      if #available(iOS 26.4, *) { [] } else { [.carPlay] }
    }
  }

  private struct AgentCallWidgetView: View {
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetContentMargins) private var margins
    let mode: BruceMode
    let roster: AgentCallWidgetRoster?

    private var copy: BruceCopy { BruceCopy(mode: mode) }

    var body: some View {
      Group {
        if let roster, !roster.agents.isEmpty {
          ViewThatFits(in: .vertical) {
            agentList(roster, limit: 3)
            agentList(roster, limit: 2)
            agentList(roster, limit: 1)
            allAgentsLink
          }
        } else {
          VStack(spacing: 6) {
            Image(systemName: "phone.fill")
              .font(.title3.weight(.semibold))
              .widgetAccentable()
              .accessibilityHidden(true)
            Text(copy.text(.localized("widget.agentCallTitle")))
              .font(.headline)
            Text(copy.text(.localized("widget.agentCallEmpty")))
              .font(.footnote)
          }
          .multilineTextAlignment(.center)
        }
      }
      .buttonStyle(.plain)
      .foregroundStyle(showsBackground ? mode.foregroundColor : .primary)
      .padding(.leading, margins.leading)
      .padding(.trailing, margins.trailing)
      .padding(.top, min(margins.top, 12))
      .padding(.bottom, min(margins.bottom, 12))
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func agentList(_ roster: AgentCallWidgetRoster, limit: Int) -> some View {
      VStack(spacing: 2) {
        ForEach(roster.agents.prefix(limit), id: \.key) { agent in
          if let url = AgentCallWidgetRoute.callURL(
            agentID: agent.id, serverID: agent.serverID, ticket: roster.ticket)
          {
            Link(destination: url) {
              HStack(spacing: 6) {
                Image(systemName: "phone.fill")
                  .imageScale(.small)
                  .widgetAccentable()
                  .accessibilityHidden(true)
                VStack(alignment: .leading) {
                  Text(agent.name)
                  if let name = agent.serverName {
                    Text(name).font(.caption2).foregroundStyle(.secondary)
                  }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
              }
              .font(.subheadline.weight(.semibold))
              .padding(.horizontal, 8)
              .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
              .background(.primary.opacity(0.08), in: .rect(cornerRadius: 9))
            }
            .accessibilityLabel(
              String(format: copy.text(.localized("widget.agentCallAction")), agent.name)
            )
            .accessibilityValue(agent.serverName ?? "")
          }
        }
        if roster.agents.count > limit { allAgentsLink }
      }
    }

    @ViewBuilder private var allAgentsLink: some View {
      if let url = AgentCallWidgetRoute.url() {
        Link(destination: url) {
          HStack(spacing: 4) {
            Text(copy.text(.localized("widget.agentCallAllAgents")))
            Image(systemName: "chevron.forward").accessibilityHidden(true)
          }
          .font(.footnote.weight(.semibold))
          .frame(maxWidth: .infinity, minHeight: 44)
          .contentShape(.rect)
        }
      }
    }
  }

  private struct AgentCallWidgetProvider: TimelineProvider {
    struct Entry: TimelineEntry {
      let date: Date
      let mode: BruceMode
      let roster: AgentCallWidgetRoster?
    }

    static let previewRoster = AgentCallWidgetRoster(agents: [
      .init(id: "house", name: "House"),
      .init(id: "family", name: "Family"),
      .init(id: "garden", name: "Garden"),
      .init(id: "kitchen", name: "Kitchen"),
    ])

    func placeholder(in context: Context) -> Entry {
      Entry(date: .now, mode: .standard, roster: Self.previewRoster)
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
      return Entry(
        date: .now, mode: isFullBruce ? .full : .standard, roster: AgentCallWidgetRoster.load())
    }
  }

  #Preview("Same name on two servers", as: .systemSmall) {
    AgentCallWidget()
  } timeline: {
    AgentCallWidgetProvider.Entry(
      date: .now, mode: .standard,
      roster: AgentCallWidgetRoster(agents: [
        .init(id: "house", name: "House", serverName: "bruce.thesuttons.name"),
        .init(
          id: "house", name: "House", serverID: "https://gateway.example",
          serverName: "gateway.example"),
      ]))
  }

  #Preview(as: .systemSmall) {
    AgentCallWidget()
  } timeline: {
    AgentCallWidgetProvider.Entry(
      date: .now, mode: .standard, roster: AgentCallWidgetProvider.previewRoster)
    AgentCallWidgetProvider.Entry(
      date: .now, mode: .full, roster: AgentCallWidgetProvider.previewRoster)
    AgentCallWidgetProvider.Entry(date: .now, mode: .standard, roster: nil)
  }
#endif

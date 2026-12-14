#if os(iOS)
  import Foundation

  enum AgentCallWidgetRoute {
    enum Destination: Equatable {
      case voice
      case call(agentID: String)
    }

    static let kind = "AgentCallWidget"

    static func url(bundleIdentifier: String? = Bundle.main.bundleIdentifier) -> URL? {
      guard let bundleIdentifier else { return nil }
      // The embedded extension adds this suffix to the app's bundle identifier.
      let suffix = ".energy-widget"
      let scheme =
        bundleIdentifier.hasSuffix(suffix)
        ? String(bundleIdentifier.dropLast(suffix.count))
        : bundleIdentifier
      return URL(string: "\(scheme)://voice")
    }

    static func callURL(
      agentID: String, ticket: UUID, bundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> URL? {
      guard let voiceURL = url(bundleIdentifier: bundleIdentifier),
        var components = URLComponents(url: voiceURL, resolvingAgainstBaseURL: false)
      else { return nil }
      components.path = "/call"
      components.queryItems = [
        URLQueryItem(name: "agent", value: agentID),
        URLQueryItem(name: "ticket", value: ticket.uuidString),
      ]
      return components.url
    }

    static func destination(in urls: [URL], roster: AgentCallWidgetRoster?) -> Destination? {
      if let roster {
        for agent in roster.agents {
          if let link = callURL(agentID: agent.id, ticket: roster.ticket), urls.contains(link) {
            return .call(agentID: agent.id)
          }
        }
      }
      guard let voiceURL = url() else { return nil }
      if urls.contains(voiceURL) { return .voice }
      let callPath = voiceURL.appending(path: "call")
      guard
        urls.contains(where: { candidate in
          var components = URLComponents(url: candidate, resolvingAgainstBaseURL: false)
          components?.query = nil
          return components?.url == callPath
        })
      else { return nil }
      return .voice
    }
  }
#endif

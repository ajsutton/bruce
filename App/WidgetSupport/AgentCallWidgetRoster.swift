#if os(iOS)
  import Foundation
  import OSLog

  struct AgentCallWidgetRoster: Codable, Sendable {
    struct AgentKey: Hashable {
      let id: String
      let serverID: String?
    }

    struct Agent: Codable, Equatable, Sendable {
      let id: String
      let name: String
      var serverID: String?
      var serverName: String?

      var key: AgentKey { AgentKey(id: id, serverID: serverID) }
    }

    let agents: [Agent]
    // A custom URL scheme is public. Only links issued to the widget may start a call.
    let ticket: UUID

    private static let storageKey = "agentCallWidgetRoster"
    private static let logger = Logger(subsystem: "net.symphonious.bruce", category: "AgentWidget")

    init(agents: [Agent], ticket: UUID = UUID()) {
      self.agents = agents
      self.ticket = ticket
    }

    static func load(from defaults: (any PreferenceValues)? = BruceSharedContainer.defaults())
      -> Self?
    {
      guard let data = defaults?.data(forKey: storageKey) else { return nil }
      do {
        return try JSONDecoder().decode(Self.self, from: data)
      } catch {
        logger.error("Could not decode the agent widget roster: \(error, privacy: .private)")
        return nil
      }
    }

    /// Returns whether WidgetKit needs a new timeline.
    static func publish(
      _ agents: [Agent], to defaults: (any PreferenceValues)? = BruceSharedContainer.defaults()
    )
      -> Bool
    {
      guard let defaults else { return false }
      if agents.isEmpty {
        guard defaults.object(forKey: storageKey) != nil else { return false }
        defaults.removeObject(forKey: storageKey)
        return true
      }
      let previous = load(from: defaults)
      guard previous?.agents != agents else { return false }
      do {
        let data = try JSONEncoder().encode(
          Self(agents: agents, ticket: previous?.ticket ?? UUID()))
        defaults.set(data, forKey: storageKey)
        return true
      } catch {
        logger.error("Could not encode the agent widget roster: \(error, privacy: .private)")
        return false
      }
    }
  }
#endif

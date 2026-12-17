#if os(iOS)
  import XCTest

  @testable import Bruce

  @MainActor
  final class AgentCallWidgetRouteTests: XCTestCase {
    func testEmbeddedWidgetOpensVoiceWithARegisteredURLScheme() throws {
      let plugIns = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
      let widget = try XCTUnwrap(
        Bundle(url: plugIns.appending(path: "BruceEnergyWidget.appex")))
      let url = try XCTUnwrap(AgentCallWidgetRoute.url(bundleIdentifier: widget.bundleIdentifier))
      let types = try XCTUnwrap(
        Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]])
      let schemes = types.compactMap { $0["CFBundleURLSchemes"] as? [String] }.flatMap { $0 }
      XCTAssertTrue(schemes.contains(try XCTUnwrap(url.scheme)))

      let delegate = BruceSceneDelegate()
      delegate.handleURLs([url])
      XCTAssertEqual(delegate.voiceRequestID, 1)
    }

    func testUnrelatedURLDoesNotOpenVoice() throws {
      let voiceURL = try XCTUnwrap(AgentCallWidgetRoute.url())
      let delegate = BruceSceneDelegate()
      delegate.handleURLs([voiceURL.appending(path: "unknown")])
      XCTAssertEqual(delegate.voiceRequestID, 0)
    }

    func testAnEmbeddedWidgetLinkSelectsTheExactAgent() throws {
      let agent = AgentCallWidgetRoster.Agent(id: "house/Jack & Jill", name: "House")
      let roster = AgentCallWidgetRoster(agents: [agent])
      let plugIns = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
      let widget = try XCTUnwrap(
        Bundle(url: plugIns.appending(path: "BruceEnergyWidget.appex")))
      let link = try XCTUnwrap(
        AgentCallWidgetRoute.callURL(
          agentID: agent.id, ticket: roster.ticket, bundleIdentifier: widget.bundleIdentifier))

      XCTAssertEqual(
        AgentCallWidgetRoute.destination(in: [link], roster: roster), .call(agentID: agent.id))
    }

    func testMatchingAgentIDsUseTheServerOnTheIssuedLink() throws {
      let roster = AgentCallWidgetRoster(agents: [
        .init(id: "house", name: "House"),
        .init(id: "house", name: "House", serverID: "https://gateway.example"),
      ])
      let legacy = try XCTUnwrap(
        AgentCallWidgetRoute.callURL(agentID: "house", ticket: roster.ticket))
      let gateway = try XCTUnwrap(
        AgentCallWidgetRoute.callURL(
          agentID: "house", serverID: "https://gateway.example", ticket: roster.ticket))

      XCTAssertEqual(
        AgentCallWidgetRoute.destination(in: [legacy], roster: roster),
        .call(agentID: "house"))
      XCTAssertEqual(
        AgentCallWidgetRoute.destination(in: [gateway], roster: roster),
        .call(agentID: "house", serverID: "https://gateway.example"))
    }

    func testLinksWithUnknownTicketsOrAgentsCannotStartACall() throws {
      let roster = AgentCallWidgetRoster(agents: [.init(id: "family", name: "Family")])
      let unknownTicket = try XCTUnwrap(
        AgentCallWidgetRoute.callURL(agentID: "family", ticket: UUID()))
      let unknownAgent = try XCTUnwrap(
        AgentCallWidgetRoute.callURL(agentID: "house", ticket: roster.ticket))

      XCTAssertEqual(
        AgentCallWidgetRoute.destination(in: [unknownAgent], roster: roster), .voice)
      XCTAssertEqual(
        AgentCallWidgetRoute.destination(in: [unknownTicket], roster: roster), .voice)
    }

    func testClearingTheWidgetRosterRevokesPreviouslyIssuedLinks() throws {
      let suite = UUID().uuidString
      let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      let agents = [AgentCallWidgetRoster.Agent(id: "family", name: "Family")]
      XCTAssertTrue(AgentCallWidgetRoster.publish(agents, to: defaults))
      let roster = try XCTUnwrap(AgentCallWidgetRoster.load(from: defaults))
      let link = try XCTUnwrap(
        AgentCallWidgetRoute.callURL(agentID: "family", ticket: roster.ticket))

      XCTAssertTrue(AgentCallWidgetRoster.publish([], to: defaults))
      XCTAssertNil(AgentCallWidgetRoster.load(from: defaults))
      XCTAssertTrue(AgentCallWidgetRoster.publish(agents, to: defaults))
      XCTAssertEqual(
        AgentCallWidgetRoute.destination(
          in: [link], roster: AgentCallWidgetRoster.load(from: defaults)), .voice)
    }
  }
#endif

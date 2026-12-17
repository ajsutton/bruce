import Combine
import XCTest

@testable import Bruce

@MainActor
final class OpenClawVoiceAgentCacheTests: XCTestCase {
  func testReopeningThePickerUsesMemoryAndANewStoreLoadsFreshAgents() async {
    let client = VoiceClientDouble()
    client.roster = [OpenClawAgent(id: "house", name: "Bruce — House", identity: nil)]
    let store = OpenClawVoiceStore(client: client, systemCall: VoiceSystemDouble())
    await transition(store, to: .choosing) { store.prepare() }
    await transition(store, to: .idle) { store.end(returnToPicker: false) }
    client.roster = [OpenClawAgent(id: "family", name: "Bruce — Family", identity: nil)]
    store.prepare()
    XCTAssertEqual(store.phase, .choosing)
    XCTAssertEqual(store.agents.map(\.id), ["house"])
    XCTAssertEqual(client.rosterCount, 1)
    XCTAssertEqual(client.connectCount, 0)
    await rosterSettles(store, as: .ready) { store.refreshAgents() }
    XCTAssertEqual(store.agents.map(\.id), ["family"])
    XCTAssertEqual(client.rosterCount, 2)
    await transition(store, to: .idle) { store.end(returnToPicker: false) }
    let freshStore = OpenClawVoiceStore(client: client, systemCall: VoiceSystemDouble())
    await transition(freshStore, to: .choosing) { freshStore.prepare() }
    XCTAssertEqual(freshStore.agents.map(\.id), ["family"])
    XCTAssertEqual(client.rosterCount, 3)
    await transition(freshStore, to: .idle) { freshStore.end(returnToPicker: false) }
  }

  func testAnExpiredSessionDuringCallStartupReturnsToAccountRecovery() async throws {
    let client = VoiceClientDouble()
    let agent = OpenClawAgent(id: "house", name: "Bruce — House", identity: nil)
    client.roster = [agent]
    let system = VoiceSystemDouble()
    let store = OpenClawVoiceStore(
      client: client, systemCall: system, makeAudio: { VoiceAudioDouble() })
    await transition(store, to: .choosing) { store.prepare() }
    client.connectSignInURL = try XCTUnwrap(URL(string: "https://example.invalid/sign-in"))
    await transition(store, to: .failed) { store.start(agent) }
    XCTAssertEqual(store.accounts.first?.status, .signInRequired)
    XCTAssertNil(store.browser)
    XCTAssertTrue(system.agents.isEmpty)
    XCTAssertTrue(client.startedAgents.isEmpty)
  }

  func testAFailedCallInvalidatesTheCacheForRetry() async {
    let client = VoiceClientDouble()
    let agent = OpenClawAgent(id: "house", name: "Bruce — House", identity: nil)
    client.roster = [agent]
    let system = VoiceSystemDouble()
    system.rejectsStart = true
    let store = OpenClawVoiceStore(
      client: client, systemCall: system, makeAudio: { VoiceAudioDouble() })
    await transition(store, to: .choosing) { store.prepare() }
    await transition(store, to: .failed) { store.start(agent) }
    client.roster = []
    await transition(store, to: .choosing) { store.prepare() }
    XCTAssertTrue(store.agents.isEmpty)
    XCTAssertEqual(client.rosterCount, 2)
    await transition(store, to: .idle) { store.end(returnToPicker: false) }
    store.prepare()
    XCTAssertEqual(store.phase, .choosing)
    XCTAssertEqual(client.rosterCount, 2)
    client.roster = [agent]
    await rosterSettles(store, as: .ready) { store.refreshAgents() }
    XCTAssertEqual(store.agents.map(\.id), [agent.id])
    XCTAssertEqual(client.rosterCount, 3)
    await transition(store, to: .idle) { store.end(returnToPicker: false) }
  }

  func testLateFailureDuringNormalHangupPreservesCachedAgents() async {
    let client = VoiceClientDouble()
    let agent = OpenClawAgent(id: "house", name: "Bruce — House", identity: nil)
    client.roster = [agent]
    let store = OpenClawVoiceStore(
      client: client, systemCall: VoiceSystemDouble(), makeAudio: { VoiceAudioDouble() })
    await transition(store, to: .choosing) { store.prepare() }
    await transition(store, to: .connected) { store.start(agent) }
    await transition(store, to: .idle) {
      store.end(returnToPicker: false)
      client.onDisconnect?()
    }
    store.prepare()
    XCTAssertEqual(store.phase, .choosing)
    XCTAssertEqual(client.rosterCount, 1)
    await transition(store, to: .idle) { store.end(returnToPicker: false) }
  }

  func testReopeningAfterCancellingRefreshLoadsAgentsBeforeShowingThemAgain() async {
    let client = VoiceClientDouble()
    client.roster = [OpenClawAgent(id: "house", name: "Bruce — House", identity: nil)]
    let store = OpenClawVoiceStore(client: client, systemCall: VoiceSystemDouble())
    await transition(store, to: .choosing) { store.prepare() }
    client.blocksRoster = true
    let loading = expectation(description: "Refreshing agents")
    client.onRoster = { loading.fulfill() }
    store.refreshAgents()
    await fulfillment(of: [loading], timeout: 3)
    await transition(store, to: .idle) {
      store.end(returnToPicker: false)
      client.finishRoster?()
    }
    XCTAssertTrue(store.agents.isEmpty)
    XCTAssertEqual(store.phase, .idle)

    client.blocksRoster = false
    client.roster = [OpenClawAgent(id: "family", identity: nil)]
    await transition(store, to: .choosing) { store.prepare() }
    XCTAssertEqual(store.agents.map(\.id), ["family"])
    XCTAssertEqual(client.rosterCount, 3)
  }

  func testExplicitRefreshFailureIsShownAndCanBeRetried() async {
    let client = VoiceClientDouble()
    client.roster = [OpenClawAgent(id: "house", name: "Bruce — House", identity: nil)]
    let store = OpenClawVoiceStore(client: client, systemCall: VoiceSystemDouble())
    await transition(store, to: .choosing) { store.prepare() }
    client.failsRoster = true
    await rosterSettles(store, as: .unavailable) { store.refreshAgents() }
    XCTAssertTrue(store.agents.isEmpty)
    client.failsRoster = false
    await rosterSettles(store, as: .ready) { store.refreshAgents() }
    XCTAssertEqual(client.rosterCount, 3)
    await transition(store, to: .idle) { store.end(returnToPicker: false) }
  }

  func testFailedRefreshClearsTheWidgetListUntilTheRosterLoadsAgain() async {
    let client = VoiceClientDouble()
    client.roster = [OpenClawAgent(id: "house", identity: nil)]
    var published: [[String]] = []
    let store = OpenClawVoiceStore(
      client: client, systemCall: VoiceSystemDouble(),
      publishAgentRoster: { published.append($0.map(\.id)) })
    await transition(store, to: .choosing) { store.prepare() }

    client.failsRoster = true
    await rosterSettles(store, as: .unavailable) { store.refreshAgents() }
    client.failsRoster = false
    client.roster = [OpenClawAgent(id: "family", identity: nil)]
    await rosterSettles(store, as: .ready) { store.refreshAgents() }

    XCTAssertEqual(published, [["house"], [], ["family"]])
    await transition(store, to: .idle) { store.end(returnToPicker: false) }
  }

  func testCallingAnAgentDuringTheInitialLoadStartsTheSelectedCall() async {
    let client = VoiceClientDouble()
    client.roster = ["house", "family"].map { OpenClawAgent(id: $0, identity: nil) }
    let store = OpenClawVoiceStore(
      client: client, systemCall: VoiceSystemDouble(), makeAudio: { VoiceAudioDouble() })

    await transition(store, to: .connected) {
      store.prepare()
      store.callAgent(id: "family")
      store.callAgent(id: "house")
    }

    XCTAssertEqual(client.rosterCount, 1)
    XCTAssertEqual(client.startedAgents, ["family"])
    await transition(store, to: .idle) { store.end(returnToPicker: false) }
  }

  func testCallingAnAgentRemovedFromTheRosterShowsTheUpdatedPicker() async {
    let client = VoiceClientDouble()
    client.roster = [OpenClawAgent(id: "family", identity: nil)]
    let store = OpenClawVoiceStore(client: client, systemCall: VoiceSystemDouble())

    await transition(store, to: .choosing) { store.callAgent(id: "house") }

    XCTAssertEqual(store.agents.map(\.id), ["family"])
    XCTAssertTrue(client.startedAgents.isEmpty)
    await transition(store, to: .idle) { store.end(returnToPicker: false) }
  }

  func testCallingAnAgentDuringHangupWaitsForThePreviousCallToClose() async throws {
    let client = VoiceClientDouble()
    client.roster = ["house", "family"].map { OpenClawAgent(id: $0, identity: nil) }
    let store = OpenClawVoiceStore(
      client: client, systemCall: VoiceSystemDouble(), makeAudio: { VoiceAudioDouble() })
    await transition(store, to: .connected) { store.callAgent(id: "house") }
    let closing = expectation(description: "The previous call is closing")
    client.blocksClose = true
    client.onClose = { closing.fulfill() }
    store.end()
    await fulfillment(of: [closing], timeout: 3)
    let finishClose = try XCTUnwrap(client.finishClose)

    store.callAgent(id: "family")
    XCTAssertEqual(client.startedAgents, ["house"])
    client.blocksClose = false
    await transition(store, to: .connected) { finishClose() }

    XCTAssertEqual(client.startedAgents, ["house", "family"])
    await transition(store, to: .idle) { store.end(returnToPicker: false) }
  }

  private func rosterSettles(
    _ store: OpenClawVoiceStore, as status: BruceVoiceAccount.Status, action: () -> Void
  ) async {
    let reached = expectation(description: "Account reaches \(status)")
    let subscription = store.$accounts.dropFirst().first(where: { $0.first?.status == status })
      .sink { _ in reached.fulfill() }
    action()
    await fulfillment(of: [reached], timeout: 3)
    withExtendedLifetime(subscription) {}
  }

  private func transition(
    _ store: OpenClawVoiceStore, to phase: OpenClawVoiceStore.Phase, action: () -> Void
  ) async {
    let reached = expectation(description: "Voice reaches \(phase)")
    let subscription = store.$phase.dropFirst().first(where: { $0 == phase }).sink { _ in
      reached.fulfill()
    }
    action()
    await fulfillment(of: [reached], timeout: 3)
    withExtendedLifetime(subscription) {}
  }
}

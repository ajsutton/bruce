import Combine
import XCTest

@testable import Bruce

@MainActor
final class BruceVoiceAccountsTests: XCTestCase {
  private let agent = OpenClawAgent(id: "house", name: "House", identity: nil)

  func testWorkingRosterCanStartACallWhileAnotherServerIsStillLoading() async throws {
    let slow = VoiceClientDouble()
    slow.blocksRoster = true
    let working = VoiceClientDouble()
    working.roster = [agent]
    let (store, server) = try makeStore(legacy: slow, gateway: working)

    await waitForPhase(.choosing, store: store) { store.prepare() }
    XCTAssertEqual(store.accounts.map(\.status), [.loading, .ready])
    XCTAssertEqual(store.agents.map(\.serverID), [server.id])

    await waitForPhase(.connected, store: store) { store.start(store.agents[0]) }
    XCTAssertEqual(working.startedAgents, [agent.id])
    XCTAssertTrue(slow.startedAgents.isEmpty)
    slow.finishRoster?()
    await waitForPhase(.idle, store: store) { store.end(returnToPicker: false) }
  }

  func testShortcutWithSharedAgentIDCanOnlyCallItsOwnServer() async throws {
    let legacy = VoiceClientDouble()
    legacy.roster = [agent]
    let gateway = VoiceClientDouble()
    gateway.roster = [agent]
    let (store, server) = try makeStore(legacy: legacy, gateway: gateway)

    await waitForPhase(.connected, store: store) {
      store.callAgent(id: self.agent.id, serverID: server.id)
    }
    XCTAssertEqual(store.agent?.serverID, server.id)
    XCTAssertEqual(gateway.startedAgents, [agent.id])
    XCTAssertTrue(legacy.startedAgents.isEmpty)
    await waitForPhase(.idle, store: store) { store.end(returnToPicker: false) }
  }

  func testMissingCredentialsAreSkippedWithoutPrompting() async throws {
    let legacy = VoiceClientDouble()
    legacy.roster = [agent]
    let gateway = VoiceClientDouble()
    gateway.savedSession = false
    let (store, _) = try makeStore(legacy: legacy, gateway: gateway)
    let settled = expectation(description: "All accounts are settled")
    let subscription = store.$accounts.first(where: { $0.map(\.status) == [.ready, .signedOut] })
      .sink { _ in settled.fulfill() }

    store.prepare()
    await fulfillment(of: [settled], timeout: 3)
    withExtendedLifetime(subscription) {}

    XCTAssertEqual(gateway.rosterCount, 0)
    XCTAssertNil(store.browser)
    XCTAssertEqual(store.agents.map(\.key), [agent.key])
  }

  func testSigningOutOfAnotherServerKeepsTheCurrentCallAndItsRoster() async throws {
    let legacy = VoiceClientDouble()
    legacy.roster = [agent]
    let gateway = VoiceClientDouble()
    gateway.roster = [agent]
    let (store, server) = try makeStore(legacy: legacy, gateway: gateway)
    await waitForPhase(.connected, store: store) { store.callAgent(id: self.agent.id) }

    try await store.signOut(of: server.id)

    XCTAssertEqual(store.phase, .connected)
    XCTAssertEqual(store.agents.map(\.key), [agent.key])
    XCTAssertEqual(gateway.logoutCount, 1)
    XCTAssertEqual(legacy.logoutCount, 0)
    XCTAssertEqual(legacy.closeCount, 0)
    await waitForPhase(.idle, store: store) { store.end(returnToPicker: false) }
  }

  func testRemovingTheMigratedServerPersistsEvenWhenTheAccountListIsEmpty() async throws {
    let name = "BruceVoiceAccountsTests." + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let makeDirectory = {
      BruceVoiceDirectory(servers: BruceVoiceServer.defaults, defaults: defaults) { _ in
        VoiceClientDouble()
      }
    }
    let directory = makeDirectory()
    let store = OpenClawVoiceStore(directory: directory, systemCall: VoiceSystemDouble())
    XCTAssertEqual(store.accounts.map(\.id), [BruceVoiceServer.legacyID])

    try await store.signOut(of: BruceVoiceServer.legacyID, removingServer: true)

    XCTAssertTrue(makeDirectory().accounts.isEmpty)
  }

  func testInvalidStoredServerIsReportedWithoutReintroducingTheOldDefault() throws {
    let name = "BruceVoiceAccountsTests." + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let stored = Data(#"[{"origin":"http://gateway.example","kind":"gateway"}]"#.utf8)
    defaults.set(stored, forKey: "voiceServers")
    let servers = BruceVoiceServer.defaults
    let directory = BruceVoiceDirectory(servers: servers, defaults: defaults) { _ in
      VoiceClientDouble()
    }

    XCTAssertTrue(directory.hasStorageError)
    XCTAssertTrue(directory.accounts.isEmpty)
    XCTAssertEqual(defaults.data(forKey: "voiceServers"), stored)
  }

  func testServerAddressesNormalizeToOneHTTPSOrigin() throws {
    let server = try XCTUnwrap(
      BruceVoiceServer(address: "  HTTPS://Agent.Example:443/ ", kind: .gateway))
    XCTAssertEqual(server.id, "https://agent.example")
    XCTAssertNil(BruceVoiceServer(address: "http://agent.example", kind: .gateway))
    XCTAssertNil(BruceVoiceServer(address: "https://user@agent.example", kind: .gateway))
    XCTAssertNil(BruceVoiceServer(address: "https://agent.example/path", kind: .gateway))
    XCTAssertNil(BruceVoiceServer(address: "https://agent.example?query", kind: .gateway))
  }

  private func makeStore(legacy: VoiceClientDouble, gateway: VoiceClientDouble) throws
    -> (OpenClawVoiceStore, BruceVoiceServer)
  {
    let server = try XCTUnwrap(BruceVoiceServer(address: "gateway.example", kind: .gateway))
    let directory = BruceVoiceDirectory(servers: BruceVoiceServer.defaults + [server]) {
      $0.id == server.id ? gateway : legacy
    }
    return (
      OpenClawVoiceStore(
        directory: directory, systemCall: VoiceSystemDouble(), makeAudio: { VoiceAudioDouble() }),
      server
    )
  }

  private func waitForPhase(
    _ phase: OpenClawVoiceStore.Phase, store: OpenClawVoiceStore, action: () -> Void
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

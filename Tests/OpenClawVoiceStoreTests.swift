import Combine
import XCTest

@testable import Bruce

@MainActor
final class OpenClawVoiceStoreTests: XCTestCase {
  private let agent = OpenClawAgent(id: "family", name: "Bruce — Family", identity: nil)

  func testPickerUsesAccessibleAgentsAndTheirConfiguredNames() async {
    let client = VoiceClientDouble()
    client.roster = [agent]
    let store = OpenClawVoiceStore(client: client, systemCall: VoiceSystemDouble())
    await transition(store, to: .choosing) { store.prepare() }
    XCTAssertEqual(store.agents.map(\.displayName), ["Bruce — Family"])
    XCTAssertTrue(client.startedAgents.isEmpty)
    await transition(store, to: .idle) { store.end(returnToPicker: false) }
  }

  func testStartingUsesTheSelectedAgentAndMutesTheActiveAudio() async {
    let client = VoiceClientDouble()
    client.roster = [agent]
    let audio = VoiceAudioDouble()
    let store = OpenClawVoiceStore(
      client: client, systemCall: VoiceSystemDouble(), makeAudio: { audio })
    await transition(store, to: .choosing) { store.prepare() }
    await transition(store, to: .connected) { store.start(self.agent) }
    XCTAssertEqual(client.startedAgents, ["family"])
    XCTAssertEqual(store.agent?.displayName, "Bruce — Family")
    store.toggleMute()
    XCTAssertTrue(store.isMuted)
    XCTAssertEqual(audio.mutedValues, [true])
    await transition(store, to: .idle) { store.end(returnToPicker: false) }
    XCTAssertTrue(audio.isClosed)
    XCTAssertEqual(client.closeCount, 1)
  }

  func testStartingAgainCreatesAnotherConversationInsteadOfResuming() async {
    let client = VoiceClientDouble()
    client.roster = [agent]
    let store = OpenClawVoiceStore(
      client: client, systemCall: VoiceSystemDouble(), makeAudio: { VoiceAudioDouble() })
    for _ in 0..<2 {
      await transition(store, to: .choosing) { store.prepare() }
      await transition(store, to: .connected) { store.start(self.agent) }
      await transition(store, to: .idle) { store.end(returnToPicker: false) }
    }
    XCTAssertEqual(client.startedAgents, ["family", "family"])
    XCTAssertEqual(client.closeCount, 2)
  }

  func testEndingDuringMicrophonePermissionNeverStartsRemoteVoice() async {
    let client = VoiceClientDouble()
    client.roster = [agent]
    let audio = VoiceAudioDouble()
    audio.blocksOffer = true
    let offered = expectation(description: "Microphone permission pending")
    audio.onOffer = { offered.fulfill() }
    let store = OpenClawVoiceStore(
      client: client, systemCall: VoiceSystemDouble(), makeAudio: { audio })
    await transition(store, to: .choosing) { store.prepare() }
    store.start(agent)
    await fulfillment(of: [offered], timeout: 2)
    await transition(store, to: .idle) {
      store.end(returnToPicker: false)
    }
    XCTAssertTrue(client.startedAgents.isEmpty)
    XCTAssertTrue(audio.isClosed)
    XCTAssertFalse(store.hasCall)
  }

  func testAConnectionFailureClosesAudioAndShowsRetry() async {
    let client = VoiceClientDouble()
    client.roster = [agent]
    let audio = VoiceAudioDouble()
    let store = OpenClawVoiceStore(
      client: client, systemCall: VoiceSystemDouble(), makeAudio: { audio })
    await transition(store, to: .choosing) { store.prepare() }
    await transition(store, to: .connected) { store.start(self.agent) }
    await transition(store, to: .failed) { client.onDisconnect?() }
    XCTAssertTrue(audio.isClosed)
    XCTAssertFalse(store.hasCall)
    XCTAssertNotNil(store.problem)
  }

  func testBriefWiFiInterruptionCanReconnectTheSameCall() async {
    let system = VoiceSystemDouble()
    let client = VoiceClientDouble()
    client.roster = [agent]
    let audio = VoiceAudioDouble()
    let store = OpenClawVoiceStore(
      client: client, systemCall: system, makeAudio: { audio })
    await transition(store, to: .choosing) { store.prepare() }
    await transition(store, to: .connected) { store.start(self.agent) }
    audio.onConnectionChange?(.disconnected)
    XCTAssertEqual(store.phase, .connecting)
    XCTAssertFalse(audio.isClosed)
    audio.onConnectionChange?(.connected)
    XCTAssertEqual(store.phase, .connected)
    XCTAssertEqual(client.startedAgents, ["family"])
    XCTAssertEqual(system.connectedCount, 1)
    await transition(store, to: .idle) { store.end(returnToPicker: false) }
  }

  func testAnAgentOutsideTheRosterCannotStartACall() async {
    let client = VoiceClientDouble()
    let store = OpenClawVoiceStore(client: client, systemCall: VoiceSystemDouble())
    await transition(store, to: .choosing) { store.prepare() }
    store.start(agent)
    XCTAssertTrue(client.startedAgents.isEmpty)
    XCTAssertEqual(store.phase, .choosing)
    await transition(store, to: .idle) { store.end(returnToPicker: false) }
  }

  func testRemovingPickerCancelsAgentSelection() async {
    let client = VoiceClientDouble()
    let store = OpenClawVoiceStore(client: client, systemCall: VoiceSystemDouble())
    await transition(store, to: .choosing) { store.prepare() }
    await transition(store, to: .idle) { BruceVoicePresentation.dismissPicker(store) }
    XCTAssertEqual(client.closeCount, 0)
  }

  func testRemovingPickerPreservesActiveConversation() async {
    let client = VoiceClientDouble()
    client.roster = [agent]
    let store = OpenClawVoiceStore(
      client: client, systemCall: VoiceSystemDouble(), makeAudio: { VoiceAudioDouble() })
    await transition(store, to: .choosing) { store.prepare() }
    await transition(store, to: .connected) { store.start(self.agent) }
    BruceVoicePresentation.dismissPicker(store)
    XCTAssertEqual(store.phase, .connected)
    XCTAssertEqual(client.closeCount, 0)
    await transition(store, to: .idle) { store.end(returnToPicker: false) }
  }

  func testClosingOneOfTwoPickersPreservesTheOtherPicker() async {
    let client = VoiceClientDouble()
    let store = OpenClawVoiceStore(client: client, systemCall: VoiceSystemDouble())
    let first = UUID()
    let second = UUID()
    store.presentPicker(id: first)
    store.presentPicker(id: second)
    await transition(store, to: .choosing) { store.prepare() }
    BruceVoicePresentation.dismissPicker(store, presenterID: first)
    BruceVoicePresentation.dismissPicker(store, presenterID: first)
    BruceVoicePresentation.dismissPicker(store, presenterID: UUID())
    XCTAssertEqual(store.phase, .choosing)
    XCTAssertEqual(client.closeCount, 0)
    await transition(store, to: .idle) {
      BruceVoicePresentation.dismissPicker(store, presenterID: second)
    }
    XCTAssertEqual(client.closeCount, 0)
  }

  func testSignInBrowserDeliverySurvivesTheInitiatingWindowClosing() throws {
    let store = OpenClawVoiceStore(client: VoiceClientDouble())
    let first = UUID()
    let second = UUID()
    store.presentPicker(id: first)
    store.presentPicker(id: second)
    let url = try XCTUnwrap(URL(string: "https://example.invalid/sign-in"))
    let browser = OpenClawVoiceStore.Browser(url: url)
    store.browser = browser
    BruceVoicePresentation.dismissPicker(store, presenterID: first)
    XCTAssertTrue(store.claimBrowserLaunch(id: browser.id))
    XCTAssertFalse(store.claimBrowserLaunch(id: browser.id))
    BruceVoicePresentation.dismissPicker(store, presenterID: second)
  }

  func testBrowserApprovalCompletesWhileTheBrowserIsStillOpen() async throws {
    let client = VoiceClientDouble()
    let approval = try XCTUnwrap(URL(string: "https://example.invalid/cdn-cgi/access/cli"))
    client.signInURL = approval
    client.blocksRoster = true
    let awaitingApproval = expectation(description: "Awaiting browser approval")
    client.onRoster = { awaitingApproval.fulfill() }
    let store = OpenClawVoiceStore(client: client, systemCall: VoiceSystemDouble())
    store.signIn(to: BruceVoiceServer.legacyID)
    await fulfillment(of: [awaitingApproval], timeout: 3)

    XCTAssertEqual(store.browser?.url, approval)
    await transition(store, to: .choosing) { client.finishRoster?() }
    XCTAssertEqual(store.accounts.first?.status, .ready)
    XCTAssertNil(store.browser)
  }

  func testDismissingTheApprovalBrowserCancelsOnlyItsOwnAttempt() async throws {
    let client = VoiceClientDouble()
    client.savedSession = false
    client.signInURL = try XCTUnwrap(URL(string: "https://example.invalid/cdn-cgi/access/cli"))
    client.blocksRoster = true
    let store = OpenClawVoiceStore(client: client, systemCall: VoiceSystemDouble())
    let awaitingApproval = expectation(description: "First browser prompted")
    client.onRoster = { awaitingApproval.fulfill() }
    store.signIn(to: BruceVoiceServer.legacyID)
    await fulfillment(of: [awaitingApproval], timeout: 3)
    let first = try XCTUnwrap(store.browser)

    store.dismissSignInBrowser(id: first.id)
    client.finishRoster?()

    XCTAssertEqual(store.phase, .choosing)
    XCTAssertNil(store.browser)
    XCTAssertNil(store.signingInAccount)
    XCTAssertEqual(store.accounts.first?.status, .signedOut)

    client.savedSession = true
    let retry = expectation(description: "Second browser prompted")
    client.onRoster = { retry.fulfill() }
    store.signIn(to: BruceVoiceServer.legacyID)
    await fulfillment(of: [retry], timeout: 3)
    let second = try XCTUnwrap(store.browser)
    store.dismissSignInBrowser(id: first.id)

    XCTAssertEqual(store.browser?.id, second.id)
    store.dismissSignInBrowser(id: second.id)
    client.finishRoster?()

    XCTAssertEqual(store.accounts.first?.status, .signInRequired)
    XCTAssertNil(store.browser)
  }

  func testDismissingApprovalReportsUnavailableCredentials() async throws {
    let client = VoiceClientDouble()
    client.signInURL = try XCTUnwrap(URL(string: "https://example.invalid/cdn-cgi/access/cli"))
    client.blocksRoster = true
    let store = OpenClawVoiceStore(client: client, systemCall: VoiceSystemDouble())
    let awaitingApproval = expectation(description: "Browser approval pending")
    client.onRoster = { awaitingApproval.fulfill() }
    store.signIn(to: BruceVoiceServer.legacyID)
    await fulfillment(of: [awaitingApproval], timeout: 3)
    let browser = try XCTUnwrap(store.browser)

    client.failsSessionRead = true
    store.dismissSignInBrowser(id: browser.id)
    client.finishRoster?()

    XCTAssertEqual(store.accounts.first?.status, .unavailable)
  }

  private func transition(
    _ store: OpenClawVoiceStore, to phase: OpenClawVoiceStore.Phase, action: () -> Void
  ) async {
    let reached = expectation(description: "Voice reaches \(phase)")
    let subscription = store.$phase.first(where: { $0 == phase }).sink { _ in reached.fulfill() }
    action()
    await fulfillment(of: [reached], timeout: 3)
    withExtendedLifetime(subscription) {}
  }
}

import XCTest

@MainActor
final class BrucePanelNavigationUITests: XCTestCase {
  private let screen = BrucePanelsScreen(application: XCUIApplication())

  override func setUp() {
    super.setUp()
    continueAfterFailure = false
  }

  override func tearDown() async throws {
    if testRun?.failureCount ?? 0 > 0 {
      screen.captureFailureArtifacts()
    }
    try await super.tearDown()
  }

  func testVoiceAccountSignOutPreservesHomeAssistant() {
    screen.launch()

    screen.openVoiceAccounts()
    screen.signOutOfVoice()
    screen.selectClimate()
    screen.openConnectionManagement()
  }

  func testAddingACustomVoiceServerOffersItsOwnSignIn() {
    screen.launch()

    screen.openVoiceAccounts()
    screen.addVoiceServer()
  }

  func testSelectingNonadjacentTabsShowsTheirPanels() {
    screen.launch()

    screen.selectEnergy()
    screen.selectClimate()
  }

  func testSwipingAcrossPanelContentDoesNotChangeTheSelectedTab() {
    screen.launch()

    screen.selectGarage()
    screen.swipePanelLeft(whileViewing: .garage)
    screen.swipePanelRight(whileViewing: .garage)
  }

  func testVerticalScrollingDoesNotChangeTheSelectedTab() {
    screen.launch()

    screen.scrollClimateVertically()
  }

  func testSwipingClimatePresetsDoesNotChangeTheSelectedTab() {
    screen.launch()

    screen.scrollClimatePresetsHorizontally()
  }
}

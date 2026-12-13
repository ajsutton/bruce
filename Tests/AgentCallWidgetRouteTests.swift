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
  }
#endif

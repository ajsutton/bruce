#if os(iOS)
  import UIKit

  @MainActor
  final class BruceSceneDelegate: NSObject, UIWindowSceneDelegate, ObservableObject {
    @Published private(set) var manageConnectionRequestID = 0
    @Published private(set) var voiceRequestID = 0

    func scene(
      _ scene: UIScene,
      willConnectTo session: UISceneSession,
      options connectionOptions: UIScene.ConnectionOptions
    ) {
      handle(connectionOptions.shortcutItem)
      handleURLs(connectionOptions.urlContexts.map(\.url))
    }

    func scene(_ scene: UIScene, openURLContexts urlContexts: Set<UIOpenURLContext>) {
      handleURLs(urlContexts.map(\.url))
    }

    func handleURLs(_ urls: [URL]) {
      guard let voiceURL = AgentCallWidgetRoute.url(), urls.contains(voiceURL) else { return }
      voiceRequestID += 1
    }

    func windowScene(
      _ windowScene: UIWindowScene,
      performActionFor shortcutItem: UIApplicationShortcutItem
    ) async -> Bool {
      handle(shortcutItem)
    }

    @discardableResult
    func handle(_ shortcutItem: UIApplicationShortcutItem?) -> Bool {
      guard shortcutItem?.type == BruceQuickAction.manageConnectionType else {
        return false
      }
      manageConnectionRequestID += 1
      return true
    }
  }
#endif

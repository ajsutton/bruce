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
      guard !urls.isEmpty,
        let destination = AgentCallWidgetRoute.destination(
          in: urls, roster: AgentCallWidgetRoster.load())
      else { return }
      voiceRequestID += 1
      if case .call(let agentID, let serverID) = destination {
        BruceVoiceRuntime.shared.store.callAgent(id: agentID, serverID: serverID)
      }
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

#if os(iOS)
  import CarPlay

  @available(iOS 26.4, *)
  @MainActor
  final class BruceCarPlaySceneDelegate: NSObject, CPTemplateApplicationSceneDelegate {
    private var coordinator: BruceCarPlayVoiceCoordinator?
    private var widgetAgent: OpenClawAgent.Key?

    func scene(
      _ scene: UIScene,
      willConnectTo session: UISceneSession,
      options connectionOptions: UIScene.ConnectionOptions
    ) {
      handleURLs(connectionOptions.urlContexts.map(\.url))
    }

    func scene(_ scene: UIScene, openURLContexts urlContexts: Set<UIOpenURLContext>) {
      handleURLs(urlContexts.map(\.url))
    }

    func templateApplicationScene(
      _ templateApplicationScene: CPTemplateApplicationScene,
      didConnect interfaceController: CPInterfaceController
    ) {
      let runtime = BruceVoiceRuntime.shared
      let coordinator = BruceCarPlayVoiceCoordinator(
        store: runtime.store, modeController: runtime.modeController,
        interfaceController: interfaceController,
        displayScale: interfaceController.carTraitCollection.displayScale)
      self.coordinator = coordinator
      let state = templateApplicationScene.activationState
      coordinator.connect(isVisible: state == .foregroundActive || state == .foregroundInactive)
      if let widgetAgent {
        self.widgetAgent = nil
        coordinator.callAgentFromWidget(id: widgetAgent.agentID, serverID: widgetAgent.serverID)
      }
    }

    func templateApplicationScene(
      _ templateApplicationScene: CPTemplateApplicationScene,
      didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
      coordinator?.disconnect()
      coordinator = nil
    }

    func sceneDidBecomeActive(_ scene: UIScene) { coordinator?.setVisible(true) }
    func sceneDidEnterBackground(_ scene: UIScene) { coordinator?.setVisible(false) }

    private func handleURLs(_ urls: [URL]) {
      guard !urls.isEmpty,
        case .call(let agentID, let serverID) = AgentCallWidgetRoute.destination(
          in: urls, roster: AgentCallWidgetRoster.load())
      else { return }
      if let coordinator {
        coordinator.callAgentFromWidget(id: agentID, serverID: serverID)
      } else {
        widgetAgent = OpenClawAgent.Key(agentID: agentID, serverID: serverID)
      }
    }
  }
#endif

#if os(iOS)
  import AVFoundation
  import CarPlay
  import Combine
  import OSLog

  @available(iOS 26.4, *)
  @MainActor
  final class BruceCarPlayVoiceCoordinator {
    private let store: OpenClawVoiceStore
    private let modeController: BruceModeController
    private weak var interfaceController: (any BruceCarPlayPresenting)?
    private let loadAvatar: @MainActor (String) async -> CGImage?
    private let displayScale: CGFloat
    private let hasMicrophonePermission: () -> Bool
    private var observations: Set<AnyCancellable> = []
    private var modeTask: Task<Void, Never>?
    private var avatarTask: Task<Void, Never>?
    private var avatars: Set<OpenClawAgent.Avatar> = []
    private var images: [OpenClawAgent.Avatar: BruceCarPlayAvatar] = [:]
    private let presenterID = UUID()
    private var generation = UUID()
    private var isConnected = false
    private var isVisible = false
    private var isPresenting = false
    private var needsRender = false
    private var selectedAgentKey: OpenClawAgent.Key?
    private var needsMicrophoneSetup = false
    private let logger = Logger(subsystem: "net.symphonious.bruce", category: "CarPlayVoice")

    init(
      store: OpenClawVoiceStore, modeController: BruceModeController,
      interfaceController: any BruceCarPlayPresenting, displayScale: CGFloat,
      hasMicrophonePermission: @escaping () -> Bool = {
        AVAudioApplication.shared.recordPermission == .granted
      },
      loadAvatar: @escaping @MainActor (String) async -> CGImage? = cachedAvatar
    ) {
      self.displayScale = displayScale
      self.loadAvatar = loadAvatar
      self.hasMicrophonePermission = hasMicrophonePermission
      self.store = store
      self.modeController = modeController
      self.interfaceController = interfaceController
    }

    private static func cachedAvatar(_ value: String) async -> CGImage? {
      let cache = OpenClawAvatarCache.shared
      if value.hasPrefix("data:image/") { return await cache.image(for: value) }
      guard let url = URL(string: value), url.scheme == "https" else { return nil }
      do {
        return try await cache.remoteImage(for: url)
      } catch {
        if !Task.isCancelled {
          Logger(subsystem: "net.symphonious.bruce", category: "CarPlayVoice")
            .error("CarPlay avatar loading failed: \(String(describing: error), privacy: .private)")
        }
        return nil
      }
    }

    func connect(isVisible: Bool = true) {
      guard !isConnected else { return }
      isConnected = true
      // objectWillChange precedes published mutations. Reconcile on the next main-actor turn.
      store.objectWillChange.sink { [weak self] in
        Task { @MainActor [weak self] in self?.render() }
      }.store(in: &observations)
      modeController.objectWillChange.sink { [weak self] in
        Task { @MainActor [weak self] in self?.render() }
      }.store(in: &observations)
      modeTask = Task { [modeController] in await modeController.restore() }
      setVisible(isVisible)
    }

    func setVisible(_ visible: Bool) {
      guard isConnected else { return }
      isVisible = visible
      if visible {
        store.presentPicker(id: presenterID)
        if store.phase == .idle { store.prepare() }
        render()
      } else {
        avatarTask?.cancel()
        avatarTask = nil
        avatars = []
        BruceVoicePresentation.dismissPicker(store, presenterID: presenterID)
      }
    }

    func disconnect() {
      isConnected = false
      isVisible = false
      generation = UUID()
      observations.removeAll()
      modeTask?.cancel()
      avatarTask?.cancel()
      BruceVoicePresentation.dismissPicker(store, presenterID: presenterID)
      interfaceController = nil
    }

    private var state: BruceCarPlayVoiceState {
      let selected =
        if let selectedAgentKey {
          store.agents.first { $0.key == selectedAgentKey }
        } else {
          store.agents.first
        }
      return BruceCarPlayVoiceState(
        phase: store.phase, agents: store.agents,
        agent: store.hasCall || store.phase == .ending ? store.agent : selected,
        isMuted: store.isMuted, problem: store.problem, mode: modeController.mode,
        needsMicrophoneSetup: needsMicrophoneSetup && !store.hasCall)
    }

    func handle(_ action: BruceCarPlayVoiceState.Action) {
      guard isConnected, isVisible else { return }
      switch action {
      case .start: startConversation()
      case .refresh: store.refreshAgents()
      case .retry:
        if needsMicrophoneSetup { startConversation() } else { store.prepare() }
      case .mute: store.toggleMute()
      case .end: store.end()
      case .cancel:
        needsMicrophoneSetup = false
        store.end(returnToPicker: false)
      }
      render()
    }

    func callAgentFromWidget(id: String, serverID: String? = nil) {
      guard isConnected, !store.hasCall else { return }
      selectedAgentKey = OpenClawAgent.Key(agentID: id, serverID: serverID)
      needsMicrophoneSetup = !hasMicrophonePermission()
      if !needsMicrophoneSetup { store.callAgent(id: id, serverID: serverID) }
      render()
    }

    private func startConversation() {
      guard store.phase == .choosing, let agent = state.agent else {
        if store.phase == .idle { store.prepare() }
        return
      }
      guard hasMicrophonePermission() else {
        needsMicrophoneSetup = true
        render()
        return
      }
      needsMicrophoneSetup = false
      store.start(agent)
    }

    private func render() {
      guard isConnected, isVisible, let interfaceController else { return }
      if hasMicrophonePermission() { needsMicrophoneSetup = false }
      if store.hasCall { selectedAgentKey = store.agent?.key }
      loadAvatars()
      if isPresenting {
        needsRender = true
        return
      }
      let state = state
      let template: CPTemplate
      if state.showsAgentList {
        let select: @MainActor @Sendable (OpenClawAgent) -> Void = { [weak self] agent in
          guard let self, self.store.phase == .choosing,
            self.store.agents.contains(where: { $0.key == agent.key })
          else { return }
          self.selectedAgentKey = agent.key
          self.handle(.start)
        }
        template = BruceCarPlayVoiceTemplates.agents(
          state: state, images: images, select: select,
          action: { [weak self] in self?.handle($0) })
      } else {
        template = BruceCarPlayVoiceTemplates.voice(state: state, images: images) { [weak self] in
          self?.handle($0)
        }
      }
      isPresenting = true
      needsRender = false
      let generation = generation
      interfaceController.present(template) { [weak self] success, error in
        guard let self, self.isConnected, self.generation == generation else { return }
        self.isPresenting = false
        if !success {
          self.logger.error(
            "CarPlay presentation failed: \(String(describing: error), privacy: .private)")
        }
        if self.needsRender { self.render() }
      }
    }

    private func loadAvatars() {
      let sources = Set(store.agents.compactMap(\.avatar))
      guard sources != avatars else { return }
      avatars = sources
      avatarTask?.cancel()
      images = images.filter { sources.contains($0.key) }
      let generation = generation
      let loadAvatar = loadAvatar
      let store = store
      avatarTask = Task { [weak self] in
        for source in sources {
          guard !Task.isCancelled else { return }
          let image =
            switch source {
            case .openClaw(let value): await loadAvatar(value)
            case .gateway:
              await store.gatewayAvatar(for: source)
            }
          guard let image else { continue }
          guard let self, !Task.isCancelled, self.generation == generation else { return }
          self.images[source] = BruceCarPlayAvatar(image: image, displayScale: self.displayScale)
          self.render()
        }
      }
    }
  }
#endif

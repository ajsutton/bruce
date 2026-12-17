import Combine
import Foundation
import OSLog

/// App-owned call lifetime: dismissing its UI or backgrounding does not end audio.
@MainActor
final class OpenClawVoiceStore: ObservableObject {
  enum Phase: Equatable {
    case idle, loading, signingIn, choosing, connecting, connected, ending, failed
  }

  struct Browser: Identifiable {
    let id = UUID()
    let url: URL
    let isWebsite: Bool
  }

  enum Problem { case connection, microphone, signIn, unavailable }

  @Published private(set) var accounts: [BruceVoiceAccount] = []
  @Published private(set) var phase = Phase.idle
  @Published private(set) var agents: [OpenClawAgent] = []
  @Published private(set) var agent: OpenClawAgent?
  @Published private(set) var isMuted = false
  @Published private(set) var problem: Problem?
  @Published var browser: Browser?
  private let directory: BruceVoiceDirectory
  private var callClient: (any OpenClawVoiceServing)?
  private let systemCall: any OpenClawSystemCalling
  private let waitForConnectionTimeout: @MainActor (Duration) async throws -> Void
  private let makeAudio: () -> any OpenClawAudioCalling
  private let publishAgentRoster: ([OpenClawAgent]) -> Void
  private var launchedBrowserID: UUID?
  private var pickerPresenters: Set<UUID> = []
  private var audio: (any OpenClawAudioCalling)?
  private var task: Task<Void, Never>?
  private var logoutTasks: [String: Task<Void, any Error>] = [:]
  private var connectionDeadline: Task<Void, Never>?
  private var browserWaiter: CheckedContinuation<Void, any Error>?
  private var generation = UUID()
  private var returnsToPicker = false
  private var pendingAgent: OpenClawAgent.Key?
  private(set) var signingInAccount: String?
  private let logger = Logger(subsystem: "net.symphonious.bruce", category: "Voice")

  init(
    directory: BruceVoiceDirectory,
    systemCall: any OpenClawSystemCalling = OpenClawSystemCall(),
    makeAudio: @escaping () -> any OpenClawAudioCalling = { OpenClawAudioCall() },
    waitForConnectionTimeout: @escaping @MainActor (Duration) async throws -> Void = {
      try await Task.sleep(for: $0)
    },
    publishAgentRoster: @escaping ([OpenClawAgent]) -> Void = { _ in }
  ) {
    self.systemCall = systemCall
    self.directory = directory
    self.makeAudio = makeAudio
    self.waitForConnectionTimeout = waitForConnectionTimeout
    self.publishAgentRoster = publishAgentRoster
    systemCall.onEnd = { [weak self] in self?.end() }
    systemCall.onMute = { [weak self] muted in self?.applyMuted(muted) }
    systemCall.onFailure = { [weak self] in self?.fail(OpenClawVoiceError.disconnected) }
    accounts = directory.accounts
    directory.onChange = { [weak self] in self?.rosterChanged() }
  }

  var hasAccountStorageError: Bool { directory.hasStorageError }

  var hasCall: Bool { phase == .connecting || phase == .connected }

  /// All visible Mac sidebars can deliver sign-in URLs; each URL opens once.
  func claimBrowserLaunch(id: UUID) -> Bool {
    guard browser?.id == id, launchedBrowserID != id else { return false }
    launchedBrowserID = id
    return true
  }

  func presentPicker(id: UUID) {
    pickerPresenters.insert(id)
    if phase == .ending { prepare() }
  }

  /// Returns true when the final picker has left, including repeated teardown callbacks.
  func removePicker(id: UUID) -> Bool {
    guard pickerPresenters.remove(id) != nil else { return false }
    if pickerPresenters.isEmpty { returnsToPicker = false }
    return pickerPresenters.isEmpty
  }

  func start(_ agent: OpenClawAgent) {
    guard phase == .choosing, let agent = agents.first(where: { $0.key == agent.key }),
      let client = directory.client(for: agent.key.accountID)
    else { return }
    pendingAgent = nil
    cancelAccountSignIn()
    self.agent = agent
    callClient = client
    let generation = generation
    client.onDisconnect = { [weak self] in
      guard let self, self.generation == generation else { return }
      self.fail(OpenClawVoiceError.disconnected)
    }
    isMuted = false
    phase = .connecting
    let audio = makeAudio()
    self.audio = audio
    observeAudio(audio, client: client, generation: generation)
    task = Task { [weak self, client, systemCall] in
      do {
        try await client.connect { _, _ in throw OpenClawVoiceError.signInRequired }
        try Task.checkCancellation()
        guard let self, self.generation == generation else { return }
        self.phase = .connecting
        let offer = try await audio.offer()
        try Task.checkCancellation()
        self.setConnectionDeadline(seconds: 60)
        try await systemCall.start(agent: agent)
        try Task.checkCancellation()
        let answer = try await client.start(agentID: agent.id, offer: offer)
        try Task.checkCancellation()
        try await audio.accept(answer: answer)
      } catch {
        guard !Task.isCancelled, self?.generation == generation else { return }
        self?.fail(error)
      }
    }
  }

  private func observeAudio(
    _ audio: any OpenClawAudioCalling, client: any OpenClawVoiceServing, generation: UUID
  ) {
    var didConnect = false
    audio.onConnectionChange = { [weak self] state in
      guard let self, self.generation == generation, self.hasCall else { return }
      switch state {
      case .connected:
        self.connectionDeadline?.cancel()
        if !didConnect {
          didConnect = true
          client.connected()
          self.systemCall.connected()
        }
        self.phase = .connected
      case .disconnected:
        self.phase = .connecting
        self.setConnectionDeadline(seconds: 10)
      case .failed:
        self.fail(OpenClawVoiceError.disconnected)
      }
    }
  }

  private func setConnectionDeadline(seconds: Double) {
    connectionDeadline?.cancel()
    let generation = generation
    let waitForConnectionTimeout = waitForConnectionTimeout
    connectionDeadline = Task { [weak self] in
      do { try await waitForConnectionTimeout(.seconds(seconds)) } catch { return }
      guard self?.generation == generation else { return }
      self?.fail(URLError(.timedOut))
    }
  }

  func toggleMute() {
    guard phase == .connected else { return }
    systemCall.setMuted(!isMuted)
  }

  private func applyMuted(_ muted: Bool) {
    guard hasCall else { return }
    isMuted = muted
    audio?.setMuted(muted)
  }

  func end(returnToPicker: Bool = true) {
    if !returnToPicker { returnsToPicker = false }
    stop(problem: nil, returnToPicker: returnToPicker && hasCall && !pickerPresenters.isEmpty)
  }

  func continueSignIn(browserID: UUID) {
    guard browser?.id == browserID, browser?.isWebsite == true, browserWaiter != nil else { return }
    browser = nil
    browserDismissed()
  }

  func browserDismissed() {
    if browser != nil { return }
    if let waiter = browserWaiter {
      browserWaiter = nil
      waiter.resume()
    } else {
      cancelAccountSignIn()
    }
  }

  private func signIn(url: URL, website: Bool) async throws {
    if agents.isEmpty { phase = .signingIn }
    browser = Browser(url: url, isWebsite: website)
    if website {
      try await withCheckedThrowingContinuation { browserWaiter = $0 }
    }
    try Task.checkCancellation()
  }

  private func fail(_ error: any Error) {
    guard phase != .ending else { return }
    logger.error("Voice connection failed: \(String(describing: error), privacy: .private)")
    let problem: Problem
    switch error {
    case OpenClawVoiceError.microphoneDenied: problem = .microphone
    case CloudflareAccessError.invalidSession, OpenClawVoiceError.signInRequired:
      problem = .signIn
    case OpenClawVoiceError.unavailable: problem = .unavailable
    default: problem = .connection
    }
    if let id = agent?.key.accountID, problem != .microphone {
      directory.markCallFailure(id, status: problem == .signIn ? .signInRequired : .unavailable)
    }
    stop(problem: problem)
  }

  private func stop(problem: Problem?, returnToPicker: Bool = false) {
    guard phase != .ending else { return }
    pendingAgent = nil
    returnsToPicker = returnToPicker
    generation = UUID()
    phase = .ending
    self.problem = problem
    connectionDeadline?.cancel()
    connectionDeadline = nil
    let previous = task
    previous?.cancel()
    let client = callClient
    client?.onDisconnect = nil
    callClient = nil
    let rosterTasks = client == nil ? directory.cancelAll() : []
    signingInAccount = nil
    clearBrowser()
    systemCall.end(failed: problem != nil)
    audio?.close()
    audio = nil
    isMuted = false
    task = Task { [weak self, client] in
      await previous?.value
      for task in rosterTasks { await task.value }
      do { try await client?.close() } catch {
        self?.logger.error("Voice close failed: \(String(describing: error), privacy: .private)")
      }
      guard let self else { return }
      self.task = nil
      if problem == nil { self.agent = nil }
      self.phase = problem == nil ? .idle : .failed
      if self.pendingAgent != nil {
        self.prepare()
        return
      }
      #if os(iOS)
        if self.returnsToPicker, !self.pickerPresenters.isEmpty { self.prepare() }
      #endif
    }
  }
}

extension OpenClawVoiceStore {
  func prepare() {
    if phase == .ending {
      let signingOut = accounts.contains {
        $0.id == agent?.key.accountID && $0.status == .signingOut
      }
      if problem == nil, !signingOut { returnsToPicker = true }
      return
    }
    guard phase == .idle || phase == .failed else { return }
    problem = nil
    agent = nil
    phase = .loading
    directory.prepare()
    rosterChanged()
  }

  func refreshAgents() {
    guard phase == .choosing else { return }
    directory.prepare(force: true)
    rosterChanged()
  }

  func callAgent(id: String, serverID: String? = nil) {
    let key = OpenClawAgent.Key(agentID: id, serverID: serverID)
    guard pendingAgent == nil, !hasCall,
      phase != .signingIn || agent == nil
    else { return }
    pendingAgent = key
    if phase == .idle || phase == .failed {
      prepare()
    } else if phase != .ending {
      rosterChanged()
    }
  }

  func signIn(to id: String) {
    guard signingInAccount == nil, callClient == nil, phase != .ending else { return }
    if phase == .idle || phase == .failed {
      problem = nil
      agent = nil
      phase = .loading
    }
    signingInAccount = id
    directory.load(id) { [weak self] url, website in
      guard let self, self.signingInAccount == id else { throw CancellationError() }
      try await self.signIn(url: url, website: website)
    }
    directory.prepare()
    rosterChanged()
  }

  func cancelAccountSignIn() {
    guard let id = signingInAccount else { return }
    signingInAccount = nil
    clearBrowser()
    if phase == .signingIn { phase = .loading }
    _ = directory.cancel(id)
  }

  func addServer(_ server: BruceVoiceServer) throws {
    try directory.add(server)
  }

  func retryAccount(_ id: String) {
    directory.load(id)
  }

  func signOut(of id: String, removingServer: Bool = false) async throws {
    if let task = logoutTasks[id] { return try await task.value }
    guard let client = directory.client(for: id) else { return }
    if pendingAgent?.accountID == id { pendingAgent = nil }
    let previousLoad = directory.beginSignOut(id)
    let ownsCall = agent?.key.accountID == id && (callClient != nil || phase == .ending)
    if ownsCall { end(returnToPicker: false) }
    let callTeardown = ownsCall ? task : nil
    let operation = Task {
      defer { logoutTasks[id] = nil }
      await previousLoad?.value
      await callTeardown?.value
      do {
        try client.logOut()
        directory.finishSignOut(id, succeeded: true)
      } catch {
        directory.finishSignOut(id, succeeded: false)
        throw error
      }
      if removingServer { try directory.remove(id) }
    }
    logoutTasks[id] = operation
    try await operation.value
  }

  private func clearBrowser() {
    browserWaiter?.resume(throwing: CancellationError())
    browserWaiter = nil
    browser = nil
  }

  private func rosterChanged() {
    if accounts != directory.accounts { accounts = directory.accounts }
    let current = accounts.flatMap(\.agents)
    if agents != current {
      agents = current
      publishAgentRoster(current)
    }
    completeAccountSignInIfNeeded()
    guard [.loading, .choosing, .signingIn].contains(phase) else {
      return
    }
    guard !startPendingAgent() else { return }
    let nextPhase: Phase =
      if !agents.isEmpty { .choosing } else if phase == .signingIn { .signingIn } else {
        accounts.contains(where: { $0.status == .loading }) ? .loading : .choosing
      }
    if phase != nextPhase { phase = nextPhase }
  }

  private func completeAccountSignInIfNeeded() {
    guard let id = signingInAccount, directory.account(id)?.status != .signingIn else { return }
    signingInAccount = nil
    clearBrowser()
    if phase == .signingIn { phase = .loading }
  }

  private func startPendingAgent() -> Bool {
    guard let key = pendingAgent else { return false }
    if let selected = agents.first(where: { $0.key == key }) {
      phase = .choosing
      start(selected)
      return true
    }
    let status = directory.account(key.accountID)?.status
    if status != .loading, status != .unchecked { pendingAgent = nil }
    return false
  }
}

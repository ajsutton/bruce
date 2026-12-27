import Foundation

@MainActor
final class HomeAssistantBatteryControlStore: ObservableObject {
  @Published private(set) var snapshot: HomeAssistantBatteryControlSnapshot
  @Published private(set) var isLive: Bool
  @Published private(set) var pending: HomeAssistantBatteryControlCommand?
  @Published private(set) var overrideChangeUnconfirmed = false
  @Published private(set) var autoExportChangeUnconfirmed = false

  private let states: (any HomeAssistantStateLoading)?
  private let controller: (any HomeAssistantBatteryControlControlling)?
  private let now: @Sendable () -> Date
  private let confirmationTimeout: Duration
  private let confirmationSleep: @Sendable (Duration) async throws -> Void
  private var access: HomeAssistantAccessState?
  private var isSuspended = false
  private var observationGeneration = UUID()
  private var operation: Operation?
  private var unconfirmedOverride: Operation?
  private var unconfirmedAutoExport: Operation?
  private var commandTask: Task<Void, Never>?
  private var confirmationTask: Task<Void, Never>?

  init(
    states: (any HomeAssistantStateLoading)? = nil,
    controller: (any HomeAssistantBatteryControlControlling)? = nil,
    snapshot: HomeAssistantBatteryControlSnapshot = .absent,
    isLive: Bool = false,
    now: @escaping @Sendable () -> Date = Date.init,
    confirmationTimeout: Duration = .seconds(45),
    confirmationSleep: @escaping @Sendable (Duration) async throws -> Void = {
      try await Task.sleep(for: $0)
    }
  ) {
    self.states = states
    self.controller = controller
    self.snapshot = snapshot
    self.isLive = isLive
    self.now = now
    self.confirmationTimeout = confirmationTimeout
    self.confirmationSleep = confirmationSleep
  }

  deinit {
    commandTask?.cancel()
    confirmationTask?.cancel()
  }

  var displayedAutoExport: Bool? {
    if case .setAutoExport(let enabled) = pending { return enabled }
    return snapshot.autoExport.value
  }

  func canSend(_ command: HomeAssistantBatteryControlCommand, at date: Date) -> Bool {
    guard isLive, pending == nil, controller != nil else { return false }
    if command.isOverrideCommand, let unconfirmedOverride,
      snapshot.cloudUpdatedAt.map({ $0 > unconfirmedOverride.sentAt }) != true
    {
      return false
    }
    return command.canSend(from: snapshot, at: date)
  }

  func synchronize(with access: HomeAssistantAccessState) async {
    guard states != nil else { return }
    observationGeneration = UUID()
    setLive(false)
    if self.access?.serverIdentity != access.serverIdentity || !access.isReady {
      invalidateOperation()
      publish(.absent)
      clearProblems()
    }
    self.access = access
    guard access.isReady else { return }
    await observeUpdates()
  }

  func observeUpdates() async {
    guard let states else { return }
    let generation = UUID()
    observationGeneration = generation
    setLive(false)
    do {
      let updates = await states.stateUpdates()
      defer { updates.cancel() }
      for try await update in updates {
        try Task.checkCancellation()
        guard observationGeneration == generation else { return }
        if update.hasCurrentStates {
          publish(HomeAssistantBatteryControlSnapshot(states: update.states))
        }
        setLive(update.phase == .live)
        reconcileConfirmation()
      }
    } catch {
      // The shared connection supervisor owns reconnection. A finished stream is stale.
    }
    guard observationGeneration == generation else { return }
    setLive(false)
  }

  func suspend() {
    isSuspended = true
    setLive(false)
    if let operation {
      rememberUnconfirmed(operation)
    }
    invalidateOperation()
  }

  func resume() {
    isSuspended = false
  }

  @discardableResult
  func send(_ command: HomeAssistantBatteryControlCommand) -> Bool {
    let sentAt = now()
    guard let controller, canSend(command, at: sentAt) else { return false }
    let expectedServer = access?.serverIdentity
    let operation = Operation(command: command, sentAt: sentAt)
    self.operation = operation
    pending = command
    clearProblem(for: command)
    commandTask = Task { [weak self] in
      do {
        try await controller.performBatteryControl(command, expectedServer: expectedServer)
        try Task.checkCancellation()
        self?.commandReturned(id: operation.id)
      } catch {
        guard !Task.isCancelled else { return }
        self?.fail(id: operation.id)
      }
    }
    return true
  }

  private func commandReturned(id: UUID) {
    guard operation?.id == id else { return }
    commandTask = nil
    operation?.didReturn = true
    reconcileConfirmation()
    guard operation?.id == id else { return }
    confirmationTask = Task { [weak self, confirmationTimeout, confirmationSleep] in
      do {
        try await confirmationSleep(confirmationTimeout)
        try Task.checkCancellation()
        self?.fail(id: id)
      } catch is CancellationError {
        return
      } catch {
        self?.fail(id: id)
      }
    }
  }

  private func reconcileConfirmation() {
    guard isLive else { return }
    if let operation, operation.didReturn,
      operation.command.isConfirmed(by: snapshot, sentAt: operation.sentAt, now: now())
    {
      invalidateOperation()
    }
    for unconfirmed in [unconfirmedOverride, unconfirmedAutoExport].compactMap({ $0 })
    where unconfirmed.command.isConfirmed(by: snapshot, sentAt: unconfirmed.sentAt, now: now()) {
      clearProblem(for: unconfirmed.command)
    }
  }

  private func fail(id: UUID) {
    guard let operation, operation.id == id else { return }
    if isLive, operation.command.isConfirmed(by: snapshot, sentAt: operation.sentAt, now: now()) {
      invalidateOperation()
      return
    }
    rememberUnconfirmed(operation)
    invalidateOperation()
  }

  private func invalidateOperation() {
    commandTask?.cancel()
    commandTask = nil
    confirmationTask?.cancel()
    confirmationTask = nil
    operation = nil
    if pending != nil { pending = nil }
  }

  private func rememberUnconfirmed(_ operation: Operation) {
    if operation.command.isOverrideCommand {
      unconfirmedOverride = operation
      if !overrideChangeUnconfirmed { overrideChangeUnconfirmed = true }
    } else {
      unconfirmedAutoExport = operation
      if !autoExportChangeUnconfirmed { autoExportChangeUnconfirmed = true }
    }
  }

  private func clearProblem(for command: HomeAssistantBatteryControlCommand) {
    if command.isOverrideCommand {
      unconfirmedOverride = nil
      if overrideChangeUnconfirmed { overrideChangeUnconfirmed = false }
    } else {
      unconfirmedAutoExport = nil
      if autoExportChangeUnconfirmed { autoExportChangeUnconfirmed = false }
    }
  }

  private func clearProblems() {
    unconfirmedOverride = nil
    unconfirmedAutoExport = nil
    if overrideChangeUnconfirmed { overrideChangeUnconfirmed = false }
    if autoExportChangeUnconfirmed { autoExportChangeUnconfirmed = false }
  }

  private func publish(_ snapshot: HomeAssistantBatteryControlSnapshot) {
    if self.snapshot != snapshot { self.snapshot = snapshot }
  }

  private func setLive(_ isLive: Bool) {
    let isLive = isLive && !isSuspended
    if self.isLive != isLive { self.isLive = isLive }
  }

  private struct Operation {
    let id = UUID()
    let command: HomeAssistantBatteryControlCommand
    let sentAt: Date
    var didReturn = false
  }
}

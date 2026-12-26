import Foundation

extension HomeAssistantConnectionSupervisor {
  func runLifecycle(
    id lifecycleID: UUID,
    trigger: HomeAssistantConnectionTrigger
  ) async {
    var nextTrigger = trigger
    while isCurrentLifecycle(lifecycleID), isRunnable, !Task.isCancelled {
      do {
        try await performAttempt(lifecycleID: lifecycleID, trigger: nextTrigger)
        return
      } catch is CancellationError {
        return
      } catch HomeAssistantAPIError.unauthorized {
        guard await refreshAfterAuthenticationRejection(lifecycleID: lifecycleID) else {
          return
        }
        nextTrigger = .authentication
      } catch {
        guard
          await recover(
            from: error,
            lifecycleID: lifecycleID,
            trigger: .transportClose
          )
        else { return }
        nextTrigger = .transportClose
      }
    }
  }

  private func performAttempt(
    lifecycleID: UUID,
    trigger: HomeAssistantConnectionTrigger
  ) async throws {
    let context = try await openAttempt(lifecycleID: lifecycleID, trigger: trigger)
    try await withTaskCancellationHandler {
      defer {
        context.connection.cancel()
        Task { await context.attempt.finish() }
      }
      let receiver = makeReceiver(
        connection: context.connection,
        attempt: context.attempt
      )
      defer { receiver.cancel() }
      transition(to: .synchronizing, trigger: .authentication)
      let pending = try await sendSubscriptions(Self.logicalEventTypes, context: context)
      guard let states = pending.first else { throw HomeAssistantAPIError.invalidResponse }
      let metadata = retryMetadataSubscriptions(
        Array(pending.dropFirst()), context: context, lifecycleID: lifecycleID
      )
      defer { metadata.cancel() }
      let heartbeat = makeHeartbeat(
        connection: context.connection,
        attempt: context.attempt,
        lifecycleID: lifecycleID,
        attemptID: context.id
      )
      defer { heartbeat.cancel() }
      do {
        try await confirmSubscription(states, context: context, lifecycleID: lifecycleID)
      } catch {
        try validateCurrent(lifecycleID: lifecycleID, access: context.access, attemptID: context.id)
        lastFailedURL = context.access.baseURL
        throw error
      }
      var synchronized = try await synchronize(context, lifecycleID: lifecycleID)
      try await consumeEvents(
        &synchronized,
        context: context,
        lifecycleID: lifecycleID
      )
    } onCancel: {
      context.connection.cancel()
      Task { await context.attempt.finish() }
    }
  }

  private func openAttempt(
    lifecycleID: UUID,
    trigger: HomeAssistantConnectionTrigger
  ) async throws -> HomeAssistantAttemptContext {
    let attemptStartedAt = clock.now()
    currentConnection = nil
    currentAttempt = nil
    currentAccess = nil
    let accesses = try await session.authenticatedWebSocketAccesses()
    guard let first = accesses.first else { throw HomeAssistantAPIError.invalidServerURL }
    try validateCurrent(lifecycleID: lifecycleID, access: first)
    acceleratedReplacementPending = false
    transition(to: .connecting, trigger: trigger)
    let attemptID = UUID()
    transition(to: .authenticating, trigger: .authentication)
    let route = try await selectAuthenticatedRoute(
      from: accesses,
      lifecycleID: lifecycleID
    )
    let access = route.access
    let connection = route.connection
    currentConnection = connection
    currentAccess = access
    do {
      try validateCurrent(lifecycleID: lifecycleID, access: access)
      try await session.validateWebSocketAccess(access)
      try validateCurrent(lifecycleID: lifecycleID, access: access)
    } catch {
      connection.cancel()
      throw error
    }
    let attempt = HomeAssistantConnectionAttempt(
      id: attemptID,
      authenticationSessionEpoch: access.authenticationSessionEpoch,
      routeCategory: access.baseURL == first.baseURL ? "preferred" : "alternate",
      now: clock.now
    )
    currentAttempt = attempt
    logMilestone("connect", startedAt: attemptStartedAt, endedAt: route.authenticationStartedAt)
    logMilestone("authenticate", startedAt: route.authenticationStartedAt)
    return HomeAssistantAttemptContext(
      id: attemptID,
      startedAt: attemptStartedAt,
      access: access,
      connection: connection,
      attempt: attempt
    )
  }

  private func synchronize(
    _ context: HomeAssistantAttemptContext,
    lifecycleID: UUID
  ) async throws -> HomeAssistantSynchronizedAttempt {
    try await session.rememberSuccessfulWebSocketAccess(context.access)
    try validateCurrent(
      lifecycleID: lifecycleID,
      access: context.access,
      attemptID: context.id
    )
    let synchronizationStartedAt = clock.now()
    let loadedStates = try await loadSnapshot(for: context)
    var snapshot = try HomeAssistantStateReconciler.mergedSnapshot(
      loadedStates,
      previousStates: latestSnapshot.orderedStates,
      previousRemovals: latestSnapshot.removals
    )
    try validateCurrent(
      lifecycleID: lifecycleID,
      access: context.access,
      attemptID: context.id
    )
    let events = try await context.attempt.beginPublishingEvents()
    // A replacement state snapshot cannot reconstruct registry or configuration changes that
    // happened while the previous transport was unavailable. Rotate once after a real data gap
    // so feature projections refresh that metadata before returning to live.
    var generation = hasSynchronizedState ? UUID() : registryGeneration
    for event in events.buffered {
      try await apply(
        event,
        context: context,
        snapshot: &snapshot,
        generation: &generation
      )
    }
    logMilestone("synchronize", startedAt: synchronizationStartedAt)
    try await publishSnapshot(
      snapshot,
      generation: generation,
      subscriptionsReady: events.subscriptionsReady,
      context: context,
      lifecycleID: lifecycleID
    )
    if events.subscriptionsReady {
      startStabilityTimer(lifecycleID: lifecycleID, attemptID: context.id)
      logMilestone("becomeLive", startedAt: context.startedAt)
    }
    return HomeAssistantSynchronizedAttempt(
      subscriptionsReady: events.subscriptionsReady,
      events: events.stream,
      snapshot: snapshot,
      generation: generation
    )
  }

  private func loadSnapshot(
    for context: HomeAssistantAttemptContext
  ) async throws -> [HomeAssistantState] {
    let apiClient = apiClient
    return try await withPhaseDeadline {
      try await apiClient.loadHomeAssistantStates()
    } onTimeout: {
      await context.attempt.finish(throwing: URLError(.timedOut))
      context.connection.cancel()
    }
  }

  private func consumeEvents(
    _ synchronized: inout HomeAssistantSynchronizedAttempt,
    context: HomeAssistantAttemptContext,
    lifecycleID: UUID
  ) async throws {
    for try await event in synchronized.events {
      try Task.checkCancellation()
      switch event {
      case .message(let data):
        try await apply(
          data,
          context: context,
          snapshot: &synchronized.snapshot,
          generation: &synchronized.generation
        )
      case .subscriptionsReady:
        synchronized.subscriptionsReady = true
        // Registry updates may have occurred before the final subscription was accepted.
        synchronized.generation = UUID()
      }
      try await publishSnapshot(
        synchronized.snapshot,
        generation: synchronized.generation,
        subscriptionsReady: synchronized.subscriptionsReady,
        context: context,
        lifecycleID: lifecycleID
      )
      if event == .subscriptionsReady {
        startStabilityTimer(lifecycleID: lifecycleID, attemptID: context.id)
        logMilestone("becomeLive", startedAt: context.startedAt)
      }
      if case .message = event { lastSuccessfulEventAt = clock.now() }
    }
    throw URLError(.networkConnectionLost)
  }

  private func makeReceiver(
    connection: any HomeAssistantWebSocketConnection,
    attempt: HomeAssistantConnectionAttempt
  ) -> Task<Void, Never> {
    Task {
      do {
        while !Task.isCancelled {
          try await attempt.receive(try await connection.receive())
        }
      } catch {
        await attempt.finish(throwing: error)
      }
    }
  }

  private func apply(
    _ data: Data,
    context: HomeAssistantAttemptContext,
    snapshot: inout HomeAssistantStateReconciler.Snapshot,
    generation: inout UUID
  ) async throws {
    let event = try decode(HomeAssistantEventMessage.self, from: data)
    guard
      event.type == "event",
      let eventType = await context.attempt.subscriptionEventType(for: event.id),
      event.event.eventType == eventType
    else { throw HomeAssistantAPIError.invalidResponse }
    if eventType == "state_changed" {
      let change = try decode(HomeAssistantStateChangedMessage.self, from: data)
      try HomeAssistantStateReconciler.apply(change.event.data, to: &snapshot)
    } else {
      generation = UUID()
    }
  }

  private func publishSnapshot(
    _ snapshot: HomeAssistantStateReconciler.Snapshot,
    generation: UUID,
    subscriptionsReady: Bool,
    context: HomeAssistantAttemptContext,
    lifecycleID: UUID
  ) async throws {
    let sessionSnapshot = await session.connectionSnapshot()
    guard
      isCurrent(
        lifecycleID: lifecycleID,
        attemptID: context.id,
        authenticationSessionEpoch: context.access.authenticationSessionEpoch
      ),
      sessionSnapshot.authenticationSessionEpoch == context.access.authenticationSessionEpoch
    else { throw HomeAssistantAPIError.staleOperation }
    latestSnapshot = snapshot
    registryGeneration = generation
    hasSynchronizedState = true
    let update =
      subscriptionsReady
      ? Update.live(snapshot.orderedStates, generation: generation)
      : Update.synchronizing(snapshot.orderedStates, generation: generation)
    latestUpdate = update
    continuations.values.forEach { $0.yield(update) }
    if subscriptionsReady, state != .live {
      terminallyFailedURLs = []
      lastFailedURL = nil
      liveSequence += 1
      transition(to: .live, trigger: .authentication)
      resolveReadinessWaiters()
    }
  }

  func decode<Message: Decodable>(
    _ type: Message.Type,
    from data: Data
  ) throws -> Message {
    do {
      return try JSONDecoder().decode(type, from: data)
    } catch {
      throw HomeAssistantAPIError.invalidResponse
    }
  }

  func validateCurrent(
    lifecycleID: UUID,
    access: HomeAssistantWebSocketAccess,
    attemptID: UUID? = nil
  ) throws {
    try Task.checkCancellation()
    guard isCurrentLifecycle(lifecycleID), isRunnable else {
      throw CancellationError()
    }
    guard
      credentialSnapshot?.authenticationSessionEpoch == access.authenticationSessionEpoch
    else { throw HomeAssistantAPIError.staleOperation }
    if let attemptID {
      guard currentAttempt?.id == attemptID else {
        throw HomeAssistantAPIError.staleOperation
      }
    }
  }

}

import Foundation

struct HomeAssistantPendingSubscription: Sendable {
  let id: Int
  let eventType: String
}

extension HomeAssistantConnectionSupervisor {
  func sendSubscriptions(
    _ eventTypes: [String],
    context: HomeAssistantAttemptContext
  ) async throws -> [HomeAssistantPendingSubscription] {
    var pending: [HomeAssistantPendingSubscription] = []
    for eventType in eventTypes {
      pending.append(try await sendSubscription(eventType, context: context))
    }
    return pending
  }

  private func sendSubscription(
    _ eventType: String,
    context: HomeAssistantAttemptContext
  ) async throws -> HomeAssistantPendingSubscription {
    let id = try await withPhaseDeadline {
      try await context.attempt.sendCommand(
        over: context.connection,
        subscription: eventType
      ) { id in
        try JSONEncoder().encode(
          HomeAssistantEventSubscription(id: id, type: "subscribe_events", eventType: eventType)
        )
      }
    } onTimeout: {
      await context.attempt.finish(throwing: URLError(.timedOut))
      context.connection.cancel()
    }
    return HomeAssistantPendingSubscription(id: id, eventType: eventType)
  }

  func confirmSubscription(
    _ initial: HomeAssistantPendingSubscription,
    context: HomeAssistantAttemptContext,
    lifecycleID: UUID
  ) async throws {
    var pending = initial
    var failures = 0
    while try await !isSubscriptionAccepted(pending, context: context) {
      if pending.eventType == "state_changed" {
        try await tryAlternateIfStatesRejected(context: context, lifecycleID: lifecycleID)
      }
      failures += 1
      // A negative result confirms that retrying the logical subscription cannot duplicate it.
      // A missing result instead invalidates the transport because acceptance is unknown.
      let delay = max(.milliseconds(250), retryPolicy.delay(afterFailure: failures))
      logSubscriptionRetry(eventType: pending.eventType, failureCount: failures, delay: delay)
      try await clock.sleep(delay, .milliseconds(100))
      try validateCurrent(lifecycleID: lifecycleID, access: context.access, attemptID: context.id)
      pending = try await sendSubscription(pending.eventType, context: context)
    }
  }

  private func tryAlternateIfStatesRejected(
    context: HomeAssistantAttemptContext,
    lifecycleID: UUID
  ) async throws {
    let accesses = try await session.currentWebSocketAccesses()
    try validateCurrent(lifecycleID: lifecycleID, access: context.access, attemptID: context.id)
    guard
      accesses.contains(where: {
        $0.baseURL != context.access.baseURL && !terminallyFailedURLs.contains($0.baseURL)
      })
    else { return }
    lastFailedURL = context.access.baseURL
    throw HomeAssistantStateSubscriptionRejected()
  }

  private func isSubscriptionAccepted(
    _ subscription: HomeAssistantPendingSubscription,
    context: HomeAssistantAttemptContext
  ) async throws -> Bool {
    let data = try await withPhaseDeadline {
      try await context.attempt.response(for: subscription.id)
    } onTimeout: {
      await context.attempt.finish(throwing: URLError(.timedOut))
      context.connection.cancel()
    }
    let response = try decode(HomeAssistantSubscriptionResult.self, from: data)
    guard response.id == subscription.id, response.type == "result" else {
      throw HomeAssistantAPIError.invalidResponse
    }
    return response.success
  }

  func retryMetadataSubscriptions(
    _ pending: [HomeAssistantPendingSubscription],
    context: HomeAssistantAttemptContext,
    lifecycleID: UUID
  ) -> Task<Void, Never> {
    Task {
      do {
        try await withThrowingTaskGroup(of: Void.self) { group in
          for subscription in pending {
            group.addTask {
              try await self.confirmSubscription(
                subscription, context: context, lifecycleID: lifecycleID)
            }
          }
          for try await _ in group {}
        }
      } catch is CancellationError {
        return
      } catch {
        if isCurrent(
          lifecycleID: lifecycleID,
          attemptID: context.id,
          authenticationSessionEpoch: context.access.authenticationSessionEpoch
        ), isRunnable {
          lastFailedURL = context.access.baseURL
        }
        await context.attempt.finish(throwing: error)
        context.connection.cancel()
      }
    }
  }
}

private struct HomeAssistantStateSubscriptionRejected: Error {}

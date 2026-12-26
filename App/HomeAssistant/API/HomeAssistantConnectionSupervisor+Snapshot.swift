import Foundation

extension HomeAssistantConnectionSupervisor {
  func loadInitialSnapshot(
    for context: HomeAssistantAttemptContext,
    lifecycleID: UUID
  ) async throws -> [HomeAssistantState] {
    // Persist the verified route concurrently with the socket read. The HTTP fallback must
    // wait for route persistence so it starts on the route that just authenticated.
    async let routePersistence: Void = session.rememberSuccessfulWebSocketAccess(context.access)
    let socketSnapshot = try await loadSocketSnapshot(for: context, lifecycleID: lifecycleID)
    try await routePersistence
    try validateCurrent(lifecycleID: lifecycleID, access: context.access, attemptID: context.id)
    if let socketSnapshot { return socketSnapshot }
    return try await loadRESTSnapshot(for: context)
  }

  private func loadSocketSnapshot(
    for context: HomeAssistantAttemptContext,
    lifecycleID: UUID
  ) async throws -> [HomeAssistantState]? {
    guard !requiresRESTSnapshot else { return nil }
    do {
      let states = try await requestSocketSnapshot(for: context)
      try validateCurrent(lifecycleID: lifecycleID, access: context.access, attemptID: context.id)
      if states == nil {
        requiresRESTSnapshot = true
        logSnapshotFallback(reason: "invalidOrRejectedResult")
      }
      return states
    } catch {
      try validateCurrent(lifecycleID: lifecycleID, access: context.access, attemptID: context.id)
      if let urlError = error as? URLError, urlError.code == .dataLengthExceedsMaximum {
        requiresRESTSnapshot = true
        logSnapshotFallback(reason: "messageTooLarge")
      }
      throw error
    }
  }

  private func requestSocketSnapshot(
    for context: HomeAssistantAttemptContext
  ) async throws -> [HomeAssistantState]? {
    let id = try await withPhaseDeadline {
      try await context.attempt.sendCommand(over: context.connection) { id in
        try HomeAssistantWebSocketCommand(type: "get_states").data(id: id)
      }
    } onTimeout: {
      await context.attempt.finish(throwing: URLError(.timedOut))
      context.connection.cancel()
    }
    let data = try await withPhaseDeadline {
      try await context.attempt.response(for: id)
    } onTimeout: {
      await context.attempt.finish(throwing: URLError(.timedOut))
      context.connection.cancel()
    }
    guard
      let response = try? decode(HomeAssistantSocketStateSnapshot.self, from: data),
      response.id == id, response.type == "result", response.success,
      let states = response.result,
      Set(states.map(\.entityID)).count == states.count
    else { return nil }
    return states
  }

  private func loadRESTSnapshot(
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
}

private struct HomeAssistantSocketStateSnapshot: Decodable {
  let id: Int
  let type: String
  let success: Bool
  let result: [HomeAssistantState]?
}

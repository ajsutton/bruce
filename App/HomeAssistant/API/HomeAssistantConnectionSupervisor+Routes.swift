import Foundation

struct HomeAssistantAuthenticatedRoute: Sendable {
  let access: HomeAssistantWebSocketAccess
  let connection: any HomeAssistantWebSocketConnection
  let authenticationStartedAt: TimeInterval
}

private struct RouteCandidate: Sendable {
  let access: HomeAssistantWebSocketAccess
  let connection: any HomeAssistantWebSocketConnection
}

private struct RouteFailure: Sendable {
  let access: HomeAssistantWebSocketAccess
  let error: any Error
}

private enum RouteResult: Sendable {
  case authenticated(HomeAssistantAuthenticatedRoute)
  case failed(RouteFailure)
}

extension HomeAssistantConnectionSupervisor {
  func selectAuthenticatedRoute(
    from accesses: [HomeAssistantWebSocketAccess],
    lifecycleID: UUID
  ) async throws -> HomeAssistantAuthenticatedRoute {
    // A route that authenticated but failed synchronization gets one alternate attempt.
    // For ordinary establishment and foreground recovery, race every configured route.
    let available = accesses.filter { !terminallyFailedURLs.contains($0.baseURL) }
    let alternatives = available.filter { $0.baseURL != lastFailedURL }
    lastFailedURL = nil
    let candidates = (alternatives.isEmpty ? available : alternatives).map {
      RouteCandidate(access: $0, connection: connector.connect(to: $0.url))
    }
    guard !candidates.isEmpty else { throw HomeAssistantAPIError.invalidServerURL }
    let result = try await withTaskCancellationHandler {
      try await raceRoutes(candidates)
    } onCancel: {
      candidates.forEach { $0.connection.cancel() }
    }
    switch result {
    case .success(let route):
      return route
    case .failure(let failure):
      try validateCurrent(lifecycleID: lifecycleID, access: failure.selected.access)
      try await session.validateWebSocketAccess(failure.selected.access)
      try validateCurrent(lifecycleID: lifecycleID, access: failure.selected.access)
      currentAccess = failure.selected.access
      terminallyFailedURLs.formUnion(failure.terminalURLs)
      throw failure.selected.error
    }
  }

  private func raceRoutes(
    _ candidates: [RouteCandidate]
  ) async throws -> Result<HomeAssistantAuthenticatedRoute, RouteRaceFailure> {
    try await withThrowingTaskGroup(of: RouteResult.self) { group in
      for candidate in candidates {
        group.addTask { await self.authenticateRoute(candidate) }
      }
      var failures: [RouteFailure] = []
      for try await result in group {
        try Task.checkCancellation()
        switch result {
        case .authenticated(let route):
          candidates.filter { $0.access.baseURL != route.access.baseURL }
            .forEach { $0.connection.cancel() }
          group.cancelAll()
          return .success(route)
        case .failed(let failure):
          failures.append(failure)
        }
      }
      return .failure(try selectFailure(from: failures))
    }
  }

  private func authenticateRoute(_ candidate: RouteCandidate) async -> RouteResult {
    do {
      let startedAt = try await authenticate(candidate)
      try Task.checkCancellation()
      return .authenticated(
        HomeAssistantAuthenticatedRoute(
          access: candidate.access,
          connection: candidate.connection,
          authenticationStartedAt: startedAt
        )
      )
    } catch {
      candidate.connection.cancel()
      return .failed(RouteFailure(access: candidate.access, error: error))
    }
  }

  private func authenticate(_ candidate: RouteCandidate) async throws -> TimeInterval {
    let connection = candidate.connection
    let requiredData = try await withPhaseDeadline {
      try await connection.receive()
    } onTimeout: {
      connection.cancel()
    }
    try Task.checkCancellation()
    let required = try decode(HomeAssistantSubscriptionMessageKind.self, from: requiredData)
    guard required.type == "auth_required" else { throw HomeAssistantAPIError.invalidResponse }
    let authenticationStartedAt = clock.now()
    let authentication = try JSONEncoder().encode(
      HomeAssistantSubscriptionAuthentication(
        type: "auth", accessToken: candidate.access.accessToken)
    )
    try await withPhaseDeadline {
      try await connection.send(authentication)
    } onTimeout: {
      connection.cancel()
    }
    let responseData = try await withPhaseDeadline {
      try await connection.receive()
    } onTimeout: {
      connection.cancel()
    }
    let response = try decode(HomeAssistantSubscriptionMessageKind.self, from: responseData)
    guard response.type == "auth_ok" else {
      if response.type == "auth_invalid" { throw HomeAssistantAPIError.unauthorized }
      throw HomeAssistantAPIError.invalidResponse
    }
    return authenticationStartedAt
  }

  private func selectFailure(from failures: [RouteFailure]) throws -> RouteRaceFailure {
    guard let first = failures.first else { throw HomeAssistantAPIError.invalidServerURL }
    let unauthorized = failures.first {
      if case HomeAssistantAPIError.unauthorized = $0.error { return true }
      return false
    }
    let transient = failures.first { !isTerminal($0.error) }
    if let unauthorized, refreshedCredentialGeneration != unauthorized.access.credentialGeneration {
      return RouteRaceFailure(selected: unauthorized, terminalURLs: [])
    }
    let selected = transient ?? unauthorized ?? first
    // An unreachable route cannot establish that the credentials or configuration are invalid.
    // Keep all routes eligible for retry when any candidate had a recoverable failure.
    let terminalURLs = transient == nil ? failures.map { $0.access.baseURL } : []
    return RouteRaceFailure(selected: selected, terminalURLs: terminalURLs)
  }
}

private struct RouteRaceFailure: Error {
  let selected: RouteFailure
  let terminalURLs: [URL]
}

import Foundation

extension HomeAssistantConnectionSupervisor: HomeAssistantWebSocketCommanding {
  func perform(_ command: HomeAssistantWebSocketCommand) async throws -> Data {
    guard disconnectPreparationID == nil else { throw HomeAssistantAPIError.noCredentials }
    activeCommandCount += 1
    defer {
      activeCommandCount -= 1
      reconcileLifecycle(trigger: .consumerIntent)
    }
    if !canPerform(command) {
      try await requireFreshLiveData()
    }
    guard
      canPerform(command),
      let connection = currentConnection,
      let attempt = currentAttempt
    else { throw HomeAssistantAPIError.staleOperation }
    let lifecycleID = runningLifecycleID
    let attemptID = attempt.id
    let id: Int
    do {
      id = try await attempt.sendCommand(over: connection) { try command.data(id: $0) }
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      if runningLifecycleID == lifecycleID, currentAttempt?.id == attemptID {
        await attempt.finish(throwing: error)
        connection.cancel()
      }
      throw error
    }
    let response = try await withPhaseDeadline {
      try await attempt.response(for: id)
    } onTimeout: {
      await attempt.finish(throwing: URLError(.timedOut))
      connection.cancel()
    }
    guard runningLifecycleID == lifecycleID, currentAttempt?.id == attemptID else {
      throw HomeAssistantAPIError.staleOperation
    }
    return response
  }
  func performBatch(_ commands: [HomeAssistantWebSocketCommand]) async throws -> [Data] {
    try await withThrowingTaskGroup(of: (Int, Data).self) { group in
      for (index, command) in commands.enumerated() {
        group.addTask { (index, try await self.perform(command)) }
      }
      var responses = [Data?](repeating: nil, count: commands.count)
      for try await (index, response) in group { responses[index] = response }
      return responses.compactMap { $0 }
    }
  }

  private func canPerform(_ command: HomeAssistantWebSocketCommand) -> Bool {
    state == .live
      || (state == .synchronizing && latestUpdate?.phase == .synchronizing
        && command.canReadDuringSynchronization)
  }

}

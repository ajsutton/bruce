import Foundation

@MainActor
extension OpenClawVoiceStore {
  convenience init(
    publishAgentRoster: @escaping ([OpenClawAgent]) -> Void = { _ in }
  ) {
    let directory = BruceVoiceDirectory(
      servers: BruceVoiceServer.defaults, defaults: UserDefaults.standard
    ) {
      switch $0.kind {
      case .gateway: BruceGatewayVoiceClient(server: $0)
      case .openClaw: OpenClawVoiceClient(server: $0)
      }
    }
    self.init(directory: directory, publishAgentRoster: publishAgentRoster)
  }

  convenience init(
    client: any OpenClawVoiceServing,
    systemCall: any OpenClawSystemCalling = OpenClawSystemCall(),
    makeAudio: @escaping () -> any OpenClawAudioCalling = { OpenClawAudioCall() },
    waitForConnectionTimeout: @escaping @MainActor (Duration) async throws -> Void = {
      try await Task.sleep(for: $0)
    },
    publishAgentRoster: @escaping ([OpenClawAgent]) -> Void = { _ in }
  ) {
    self.init(
      directory: BruceVoiceDirectory(servers: BruceVoiceServer.defaults) { _ in client },
      systemCall: systemCall, makeAudio: makeAudio,
      waitForConnectionTimeout: waitForConnectionTimeout, publishAgentRoster: publishAgentRoster)
  }
}

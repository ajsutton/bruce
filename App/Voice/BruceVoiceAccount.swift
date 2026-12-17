struct BruceVoiceAccount: Identifiable, Equatable {
  enum Status: Equatable {
    case unchecked, loading, signingIn, signedOut, signInRequired, slackLinkRequired, noAccess
    case unavailable, ready, signingOut
  }

  let server: BruceVoiceServer
  var id: String { server.id }
  var status: Status = .unchecked
  var hasSavedSession = false
  var agents: [OpenClawAgent] = []

  static func nextAction(in accounts: [Self]) -> Self? {
    accounts.first {
      [.signInRequired, .slackLinkRequired, .noAccess, .unavailable].contains($0.status)
    }
      ?? accounts.first { $0.status == .signedOut }
  }

}

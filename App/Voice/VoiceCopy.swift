import Foundation

struct VoiceCopy {
  let mode: BruceMode

  func text(_ key: String.LocalizationValue) -> String {
    BruceCopy(mode: mode).text(.localized(key))
  }

  var agents: String { text("voice.agents") }
  var setupRequired: String { text("voice.setupRequired") }
  var hideCall: String { text("voice.hideCall") }
  var hideCallHint: String { text("voice.hideCallHint") }
  var startHint: String { text("voice.startHint") }
  var openSettings: String { text("voice.openSettings") }
  var privacy: String { text("voice.privacy") }
  var title: String { text("voice.title") }
  var chooseAgent: String { text("voice.chooseAgent") }
  var refreshAgents: String { text("voice.refreshAgents") }
  var loading: String { text("voice.loading") }
  var connecting: String { text("voice.connecting") }
  var connected: String { text("voice.connected") }
  var muted: String { text("voice.muted") }
  var mute: String { text("voice.mute") }
  var unmute: String { text("voice.unmute") }
  var end: String { text("voice.end") }
  var done: String { text("voice.done") }
  var retry: String { text("voice.retry") }
  var logOut: String { text("voice.logOut") }
  var loggingOut: String { text("voice.loggingOut") }
  var logoutFailed: String { text("voice.logoutFailed") }
  var signIn: String { text("voice.signIn") }
  var continueSignIn: String { text("voice.continueSignIn") }
  var signInDescription: String { text("voice.signInDescription") }
  var empty: String { text("voice.empty") }
  var failed: String { text("voice.failed") }
  var ending: String { text("voice.ending") }
  var returnToCall: String { text("voice.returnToCall") }

  var accountStorageUnavailable: String { text("voice.accountStorageUnavailable") }
  var accounts: String { text("voice.accounts") }
  var accountStatus: String { text("voice.accountStatus") }
  var addServer: String { text("voice.addServer") }
  var addServerDescription: String { text("voice.addServerDescription") }
  var accountActionFailed: String { text("voice.accountActionFailed") }
  var serverAddress: String { text("voice.serverAddress") }
  var serverType: String { text("voice.serverType") }
  var invalidServerAddress: String { text("voice.invalidServerAddress") }
  var serverAlreadyAdded: String { text("voice.serverAlreadyAdded") }
  var removeServer: String { text("voice.removeServer") }
  var removeServerFailed: String { text("voice.removeServerFailed") }
  var cancel: String { text("voice.cancel") }
  var cancelSignIn: String { text("voice.cancelSignIn") }
  var add: String { text("voice.add") }
  var signInAgain: String { text("voice.signInAgain") }
  var viewAccountSetup: String { text("voice.viewAccountSetup") }

  func accountAction(_ action: String, server: BruceVoiceServer) -> String {
    String(format: text("voice.accountActionAccessibility"), action, server.name)
  }

  func signInTo(_ name: String) -> String {
    String(format: text("voice.signInTo"), name)
  }

  func removeServerMessage(_ name: String) -> String {
    String(format: text("voice.removeServerMessage"), name)
  }

  func serverKind(_ kind: BruceVoiceServer.Kind) -> String {
    switch kind {
    case .gateway: text("voice.serverKindGateway")
    case .openClaw: text("voice.serverKindOpenClaw")
    }
  }

  func status(_ status: BruceVoiceAccount.Status) -> String {
    switch status {
    case .unchecked, .loading: loading
    case .signingIn: text("voice.accountSigningIn")
    case .signedOut: text("voice.accountSignedOut")
    case .signInRequired: text("voice.accountSignInRequired")
    case .slackLinkRequired: text("voice.accountSlackLinkRequired")
    case .noAccess: text("voice.accountNoAccess")
    case .unavailable: text("voice.accountUnavailable")
    case .ready: text("voice.accountReady")
    case .signingOut: loggingOut
    }
  }

  func message(_ problem: OpenClawVoiceStore.Problem?) -> String {
    switch problem {
    case .microphone: text("voice.microphoneProblem")
    case .signIn: text("voice.signInProblem")
    case .unavailable: text("voice.unavailableProblem")
    case .connection, nil: text("voice.connectionProblem")
    }
  }
}

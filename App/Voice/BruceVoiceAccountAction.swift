import SwiftUI

struct BruceVoiceAccountAction: View {
  let account: BruceVoiceAccount
  let store: OpenClawVoiceStore
  let mode: BruceMode

  private var copy: VoiceCopy { VoiceCopy(mode: mode) }

  @ViewBuilder var body: some View {
    switch account.status {
    case .signedOut:
      Button(copy.signInTo(account.server.name)) { store.signIn(to: account.id) }
        .disabled(store.signingInAccount != nil)
    case .signInRequired:
      Button(copy.signInAgain) { store.signIn(to: account.id) }
        .accessibilityLabel(copy.accountAction(copy.signInAgain, server: account.server))
        .disabled(store.signingInAccount != nil)
    case .slackLinkRequired:
      Link(
        copy.viewAccountSetup,
        destination: account.server.origin.appending(path: "settings/identities")
      )
      .accessibilityLabel(copy.accountAction(copy.viewAccountSetup, server: account.server))
      retry
    case .noAccess, .unavailable:
      retry
    case .unchecked, .loading, .signingIn, .signingOut, .ready:
      EmptyView()
    }
  }

  private var retry: some View {
    Button(copy.retry) {
      if account.hasSavedSession {
        store.retryAccount(account.id)
      } else {
        store.signIn(to: account.id)
      }
    }
    .accessibilityLabel(copy.accountAction(copy.retry, server: account.server))
  }
}

import SwiftUI

struct BruceVoiceEmptyView: View {
  @ObservedObject var store: OpenClawVoiceStore
  let mode: BruceMode
  let openAccounts: () -> Void

  private var copy: VoiceCopy { VoiceCopy(mode: mode) }

  private var account: BruceVoiceAccount? {
    BruceVoiceAccount.nextAction(in: store.accounts)
  }

  var body: some View {
    ContentUnavailableView {
      Label(
        store.accounts.contains { $0.hasSavedSession } ? copy.empty : copy.title,
        systemImage: "person.crop.circle")
    } description: {
      if store.hasAccountStorageError {
        Text(copy.accountStorageUnavailable)
      } else if let account {
        Text(copy.status(account.status))
      } else if store.accounts.isEmpty {
        Text(copy.addServerDescription)
      }
    } actions: {
      if let account {
        BruceVoiceAccountAction(account: account, store: store, mode: mode)
          .buttonStyle(.borderedProminent)
      }
      if store.accounts.isEmpty || account != nil {
        Button(copy.accounts, action: openAccounts)
      }
    }
  }
}

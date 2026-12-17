import SwiftUI

struct BruceVoiceAccountsView: View {
  @Environment(\.dismiss) private var dismiss
  @ObservedObject var store: OpenClawVoiceStore
  let mode: BruceMode
  @State private var showsAddServer = false
  @State private var removal: BruceVoiceAccount?
  @State private var problem: String?

  private var copy: VoiceCopy { VoiceCopy(mode: mode) }

  var body: some View {
    Form {
      ForEach(store.accounts) { account in
        Section {
          LabeledContent(copy.accountStatus, value: copy.status(account.status))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(copy.accountAction(copy.accountStatus, server: account.server))
            .accessibilityValue(copy.status(account.status))
          BruceVoiceAccountAction(account: account, store: store, mode: mode)
          if account.status == .signingIn {
            Text(copy.signInDescription).foregroundStyle(.secondary)
            Button(copy.cancelSignIn, role: .cancel, action: store.cancelAccountSignIn)
              .accessibilityLabel(copy.accountAction(copy.cancelSignIn, server: account.server))
          }
          if account.hasSavedSession {
            Button(copy.logOut, role: .destructive) {
              Task { await signOut(account, remove: false) }
            }
            .accessibilityLabel(copy.accountAction(copy.logOut, server: account.server))
            .disabled(account.status == .signingOut)
          }
          Button(copy.removeServer, role: .destructive) { removal = account }
            .accessibilityLabel(copy.accountAction(copy.removeServer, server: account.server))
            .disabled(account.status == .signingOut)
        } header: {
          Text(account.server.name)
        }
      }
      if store.hasAccountStorageError {
        Text(copy.accountStorageUnavailable)
      } else if store.accounts.isEmpty {
        Text(copy.addServerDescription)
      }
    }
    .formStyle(.grouped)
    #if os(macOS)
      .safeAreaInset(edge: .top, spacing: 0) {
        VStack(alignment: .leading, spacing: 0) {
          Text(copy.accounts)
          .font(.headline)
          .accessibilityAddTraits(.isHeader)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding()
          Divider()
        }
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        VStack(spacing: 0) {
          Divider()
          HStack {
            if !store.hasAccountStorageError {
              addServerButton.labelStyle(.titleAndIcon)
            }
            Spacer()
            Button(copy.done) { dismiss() }
            .keyboardShortcut(.cancelAction)
          }
          .padding()
        }
        .background(.bar)
      }
      .frame(minWidth: 360, idealWidth: 440, minHeight: 400, idealHeight: 500)
    #else
      .navigationTitle(copy.accounts)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if !store.hasAccountStorageError {
          ToolbarItem(placement: .primaryAction) { addServerButton }
        }
      }
    #endif
    .sheet(isPresented: $showsAddServer) {
      BruceVoiceAddServerView(store: store, mode: mode)
    }
    .confirmationDialog(
      copy.removeServer,
      isPresented: Binding(
        get: { removal != nil }, set: { if !$0 { removal = nil } }
      ), presenting: removal
    ) { account in
      Button(copy.removeServer, role: .destructive) {
        Task { await signOut(account, remove: true) }
      }
    } message: { account in
      Text(copy.removeServerMessage(account.server.name))
    }
    .alert(
      copy.accountActionFailed,
      isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
    ) {
      Button(copy.done, role: .cancel) {}
    } message: {
      Text(problem ?? "")
    }
  }

  private var addServerButton: some View {
    Button(copy.addServer, systemImage: "plus") { showsAddServer = true }
      .accessibilityIdentifier(BruceAccessibilityIdentifier.voiceAddServer)
  }

  private func signOut(_ account: BruceVoiceAccount, remove: Bool) async {
    do {
      try await store.signOut(of: account.id, removingServer: remove)
    } catch {
      problem = remove ? copy.removeServerFailed : copy.logoutFailed
    }
  }
}

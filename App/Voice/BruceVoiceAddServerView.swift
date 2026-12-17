import Accessibility
import SwiftUI

struct BruceVoiceAddServerView: View {
  @Environment(\.dismiss) private var dismiss
  let store: OpenClawVoiceStore
  let mode: BruceMode
  @State private var address = ""
  @State private var kind = BruceVoiceServer.Kind.gateway
  @State private var problem: String?

  private var copy: VoiceCopy { VoiceCopy(mode: mode) }

  var body: some View {
    #if os(macOS)
      VStack(alignment: .leading, spacing: 0) {
        Text(copy.addServer)
          .font(.headline)
          .accessibilityAddTraits(.isHeader)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding()
        Divider()
        form
        Divider()
        HStack {
          Spacer()
          cancelButton.keyboardShortcut(.cancelAction)
          addButton.keyboardShortcut(.defaultAction)
        }
        .padding()
        .background(.bar)
      }
      .frame(minWidth: 360, minHeight: 220)
      .background(.background)
    #else
      NavigationStack {
        form
          .navigationTitle(copy.addServer)
          .toolbar {
            ToolbarItem(placement: .cancellationAction) { cancelButton }
            ToolbarItem(placement: .confirmationAction) { addButton }
          }
      }
    #endif
  }

  private var form: some View {
    Form {
      TextField(copy.serverAddress, text: $address, prompt: Text(verbatim: "bruce.example.com"))
        #if os(iOS)
          .textContentType(.URL)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .keyboardType(.URL)
        #endif
        .accessibilityIdentifier(BruceAccessibilityIdentifier.voiceServerAddress)
      Picker(copy.serverType, selection: $kind) {
        ForEach(BruceVoiceServer.Kind.allCases, id: \.self) { kind in
          Text(copy.serverKind(kind)).tag(kind)
        }
      }
      if let problem {
        Text(problem).foregroundStyle(.red)
      }
    }
    .formStyle(.grouped)
    .onChange(of: address) { problem = nil }
    .onChange(of: kind) { problem = nil }
    .onChange(of: problem) {
      if let problem { AccessibilityNotification.Announcement(problem).post() }
    }
  }

  private var cancelButton: some View {
    Button(copy.cancel, role: .cancel) { dismiss() }
  }

  private var addButton: some View {
    Button(copy.add, action: add)
      .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
  }

  private func add() {
    guard let server = BruceVoiceServer(address: address, kind: kind) else {
      problem = copy.invalidServerAddress
      return
    }
    do {
      try store.addServer(server)
      dismiss()
    } catch OpenClawVoiceError.duplicateServer {
      problem = copy.serverAlreadyAdded
    } catch {
      problem = copy.accountActionFailed
    }
  }
}

#Preview("Add a voice server") {
  BruceVoiceAddServerView(store: makeEmptyVoicePreviewStore(), mode: .standard)
}

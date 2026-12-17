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
    NavigationStack {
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
      .navigationTitle(copy.addServer)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(copy.cancel, role: .cancel) { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(copy.add, action: add)
            .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
    }
    #if os(macOS)
      .frame(minWidth: 360, minHeight: 220)
    #endif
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

import SwiftUI

struct BruceVoiceDestinationView: View {
  @Environment(\.bruceVoiceStore) private var store
  let mode: BruceMode

  var body: some View {
    if let store {
      BruceVoiceView(store: store, mode: mode, isEmbedded: true)
    } else {
      ContentUnavailableView(VoiceCopy(mode: mode).title, systemImage: "waveform")
    }
  }
}

#Preview("Agents from two servers") {
  BruceVoiceDestinationView(mode: .standard)
    .environment(\.bruceVoiceStore, makeVoicePreviewStore())
}

#Preview("Two servers at an accessibility text size") {
  BruceVoiceDestinationView(mode: .full)
    .environment(\.bruceVoiceStore, makeVoicePreviewStore())
    .dynamicTypeSize(.accessibility2)
}

#Preview("Accounts needing attention") {
  VoiceAccountsPreview()
}

#Preview("No voice servers") {
  BruceVoiceDestinationView(mode: .standard)
    .environment(\.bruceVoiceStore, makeEmptyVoicePreviewStore())
}

@MainActor
private struct VoiceAccountsPreview: View {
  @StateObject private var store = makeVoiceAccountsPreviewStore()

  var body: some View {
    Group {
      #if os(macOS)
        BruceVoiceAccountsView(store: store, mode: .full)
      #else
        NavigationStack {
          BruceVoiceAccountsView(store: store, mode: .full)
        }
      #endif
    }
    .task { store.signIn(to: "https://signing-in.example") }
  }
}

@MainActor
private func makeVoicePreviewStore() -> OpenClawVoiceStore {
  let gateway = BruceVoiceServer(address: "gateway.example", kind: .gateway)
  let servers = BruceVoiceServer.defaults + [gateway].compactMap { $0 }
  let directory = BruceVoiceDirectory(servers: servers) { server in
    PreviewVoiceDestinationClient(includesFamily: server.kind == .openClaw)
  }
  return OpenClawVoiceStore(directory: directory)
}

@MainActor
private func makeVoiceAccountsPreviewStore() -> OpenClawVoiceStore {
  let statuses: [(String, BruceVoiceAccount.Status)] = [
    ("offline.example", .unavailable),
    ("slack-link.example", .slackLinkRequired),
    ("permission.example", .noAccess),
    ("signed-out.example", .signedOut),
    ("signing-in.example", .signingIn),
  ]
  let servers = statuses.compactMap { BruceVoiceServer(address: $0.0, kind: .gateway) }
  let directory = BruceVoiceDirectory(servers: servers) { server in
    let status = statuses.first { $0.0 == server.name }?.1 ?? .ready
    return PreviewVoiceDestinationClient(status: status)
  }
  return OpenClawVoiceStore(directory: directory)
}

@MainActor
func makeEmptyVoicePreviewStore() -> OpenClawVoiceStore {
  let directory = BruceVoiceDirectory(servers: []) { _ in PreviewVoiceDestinationClient() }
  return OpenClawVoiceStore(directory: directory)
}

@MainActor
private final class PreviewVoiceDestinationClient: OpenClawVoiceServing {
  var onDisconnect: (() -> Void)?
  let status: BruceVoiceAccount.Status
  let includesFamily: Bool

  init(status: BruceVoiceAccount.Status = .ready, includesFamily: Bool = false) {
    self.status = status
    self.includesFamily = includesFamily
  }

  func hasSavedSession() throws -> Bool { ![.signedOut, .signingIn].contains(status) }

  func agents(signIn: @escaping BruceVoiceSignIn) async throws
    -> [OpenClawAgent]
  {
    switch status {
    case .unavailable: throw OpenClawVoiceError.unavailable
    case .slackLinkRequired: throw OpenClawVoiceError.slackLinkRequired
    case .noAccess: throw OpenClawVoiceError.agentAccessDenied
    case .signingIn:
      if let url = URL(string: "https://signing-in.example/cdn-cgi/access/cli") {
        try signIn(url)
        try await Task.sleep(for: .seconds(60))
      }
    case .unchecked, .loading, .signedOut, .signInRequired, .ready, .signingOut: break
    }
    let house = OpenClawAgent(id: "house", name: "Bruce — House", identity: nil)
    let family = OpenClawAgent(id: "family", name: "Bruce — Family", identity: nil)
    return includesFamily ? [house, family] : [house]
  }

  func connect(signIn: @escaping BruceVoiceSignIn) async throws {}

  func start(agentID: String, offer: String) async throws -> String {
    throw OpenClawVoiceError.unavailable
  }
  func connected() {}
  func close() async throws {}
  func logOut() throws {}
}

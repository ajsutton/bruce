#if os(iOS)
  import WidgetKit

  /// UIKit can launch the CarPlay scene without ever creating the SwiftUI phone window.
  /// Both entry points resolve the same app-lifetime call and presentation mode here.
  @MainActor
  final class BruceVoiceRuntime {
    static let shared = BruceVoiceRuntime()
    let store = OpenClawVoiceStore(publishAgentRoster: { agents in
      let roster = agents.map { AgentCallWidgetRoster.Agent(id: $0.id, name: $0.displayName) }
      if AgentCallWidgetRoster.publish(roster) {
        WidgetCenter.shared.reloadTimelines(ofKind: AgentCallWidgetRoute.kind)
      }
    })
    let modeController = BruceModeController()
    private init() {}
  }
#endif

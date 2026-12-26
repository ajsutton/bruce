import SwiftUI

@MainActor
enum HomeAssistantRefreshCoordinator {
  static func shouldObserveUpdates(while scenePhase: ScenePhase, isLeavingForeground: Bool = false)
    -> Bool
  {
    scenePhase == .active || (scenePhase == .inactive && !isLeavingForeground)
  }

  static func sceneDidChange(
    to scenePhase: ScenePhase,
    refreshLocalPreferences: () -> Void
  ) {
    guard scenePhase == .active else { return }
    refreshLocalPreferences()
  }
}

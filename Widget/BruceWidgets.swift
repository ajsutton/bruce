import SwiftUI
import WidgetKit

@main
struct BruceWidgets: WidgetBundle {
  var body: some Widget {
    EnergyWidget()
    #if os(iOS)
      AgentCallWidget()
    #endif
  }
}

#if os(iOS)
  import Foundation

  enum AgentCallWidgetRoute {
    static let kind = "AgentCallWidget"

    static func url(bundleIdentifier: String? = Bundle.main.bundleIdentifier) -> URL? {
      guard let bundleIdentifier else { return nil }
      // The embedded extension adds this suffix to the app's bundle identifier.
      let suffix = ".energy-widget"
      let scheme =
        bundleIdentifier.hasSuffix(suffix)
        ? String(bundleIdentifier.dropLast(suffix.count))
        : bundleIdentifier
      return URL(string: "\(scheme)://voice")
    }
  }
#endif

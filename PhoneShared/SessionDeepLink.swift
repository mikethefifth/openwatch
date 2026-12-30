import Foundation

/// Links used by iPhone surfaces and the app.
///
/// Widgets and Live Activities can only open their own containing app, so the
/// phone's Live Activity uses `ocwatch://opencode/...`; ContentView receives
/// that URL and immediately hands it to the OpenCode app (`opencode://...`).
/// The Apple Watch Smart Stack keeps using `ocwatch://session/<id>` to launch
/// the Watch app directly.
enum SessionDeepLink {
  static let openWatchScheme = "ocwatch"
  static let openCodeScheme = "opencode"

  /// Handoff URL stored in a phone Live Activity.
  static func openCodeHandoff(sessionID: String?) -> URL {
    var components = URLComponents()
    components.scheme = openWatchScheme
    components.host = "opencode"
    if let sessionID, !sessionID.isEmpty {
      components.path = "/session/\(sessionID)"
    }
    return components.url ?? URL(string: "\(openWatchScheme)://opencode")!
  }

  /// The URL the OpenCode mobile app understands.
  static func openCode(sessionID: String?) -> URL {
    if let sessionID, !sessionID.isEmpty,
       let encoded = sessionID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
       let url = URL(string: "\(openCodeScheme)://session/\(encoded)") {
      return url
    }
    return URL(string: "\(openCodeScheme)://last-session") ?? URL(string: "\(openCodeScheme)://")!
  }

  static func watchSession(_ sessionID: String) -> URL? {
    guard !sessionID.isEmpty else { return nil }
    return URL(string: "\(openWatchScheme)://session/\(sessionID)")
  }

  static func watchHome() -> URL? {
    URL(string: "\(openWatchScheme)://home")
  }
}

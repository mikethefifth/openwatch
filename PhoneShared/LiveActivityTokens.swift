import Foundation

/// APNs tokens ActivityKit hands out for Live Activities. They are not
/// secrets, so they live in defaults and can be read for a push sender:
/// - `startToken`: push-to-start token for the Live Activity type.
/// - `activityTokens`: per-activity update tokens keyed by activity id.
@MainActor
final class LiveActivityTokens {
  static let shared = LiveActivityTokens()
  static let changed = Notification.Name("ocwatch.liveActivityTokensChanged")
  private let defaults = UserDefaults.standard
  private let startKey = "phone.liveactivity.startToken"
  private let mapKey = "phone.liveactivity.activityTokens"

  var startToken: String? { defaults.string(forKey: startKey) }

  var activityTokens: [String: String] {
    defaults.dictionary(forKey: mapKey) as? [String: String] ?? [:]
  }

  func setStartToken(_ hex: String) {
    guard startToken != hex else { return }
    defaults.set(hex, forKey: startKey)
    NotificationCenter.default.post(name: Self.changed, object: nil)
  }

  func setActivityToken(_ hex: String, for id: String) {
    var map = activityTokens
    guard map[id] != hex else { return }
    map[id] = hex
    defaults.set(map, forKey: mapKey)
    NotificationCenter.default.post(name: Self.changed, object: nil)
  }

  func removeActivity(_ id: String) {
    var map = activityTokens
    guard map.removeValue(forKey: id) != nil else { return }
    defaults.set(map, forKey: mapKey)
    NotificationCenter.default.post(name: Self.changed, object: nil)
  }

  func prune(keeping ids: Set<String>) {
    let map = activityTokens.filter { ids.contains($0.key) }
    if map.count != activityTokens.count {
      defaults.set(map, forKey: mapKey)
      NotificationCenter.default.post(name: Self.changed, object: nil)
    }
  }
}

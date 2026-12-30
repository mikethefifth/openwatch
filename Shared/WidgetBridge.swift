import Foundation

/// What a complication needs to know without opening the app.
struct WatchGlance: Codable, Equatable, Sendable {
  var needsYou: Int = 0
  var working: Int = 0
  var topSessionID: String?
  var topTitle: String?
  var topRequest: String?
  var updatedAt: Date = .distantPast

  var isClear: Bool { needsYou == 0 && working == 0 }

  var headline: String {
    if needsYou == 1 { return "1 needs you" }
    if needsYou > 1 { return "\(needsYou) need you" }
    if working > 0 { return "\(working) working" }
    return "All clear"
  }
}

/// Token Pass numbers the iPhone sends to the Watch, so the Token Pass
/// complication can draw the same rings without calling Vercel or holding a
/// key. Numbers only — no credential ever leaves the phone.
struct WatchUsage: Codable, Equatable, Sendable {
  var windowUsedUSD: Double?
  var windowLimitUSD: Double?
  var windowResetsAt: Date?
  var monthlyFraction: Double?
  var monthlyRemainingUSD: Double?
  var monthlyGrantUSD: Double?
  var monthlyResetsAt: Date?
  var hasPass: Bool = false
  var updatedAt: Date = .distantPast

  var windowFraction: Double? {
    guard let used = windowUsedUSD, let limit = windowLimitUSD, limit > 0 else { return nil }
    return min(1, max(0, used / limit))
  }

  var hasData: Bool { hasPass || windowFraction != nil || monthlyFraction != nil }
  var isFresh: Bool { updatedAt != .distantPast }
}

/// The Watch app and its WidgetKit extension share one container. The glance
/// record is small and contains no secret; the server config (including the
/// pairing token) is mirrored only so the complication can refresh on its own.
/// It stays inside the app's group container on the Watch.
enum WidgetBridge {
  static let appGroup = "group.com.freddymurrays.ocwatch"
  private static let glanceKey = "watch.glance"
  private static let usageKey = "watch.usage"

  private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

  static func saveGlance(_ glance: WatchGlance) {
    guard let data = try? JSONEncoder().encode(glance) else { return }
    defaults?.set(data, forKey: glanceKey)
  }

  static func glance() -> WatchGlance {
    guard let data = defaults?.data(forKey: glanceKey),
          let glance = try? JSONDecoder().decode(WatchGlance.self, from: data) else {
      return WatchGlance()
    }
    return glance
  }

  static func saveUsage(_ usage: WatchUsage) {
    guard let data = try? JSONEncoder().encode(usage) else { return }
    defaults?.set(data, forKey: usageKey)
  }

  static func usage() -> WatchUsage? {
    guard let data = defaults?.data(forKey: usageKey),
          let usage = try? JSONDecoder().decode(WatchUsage.self, from: data) else {
      return nil
    }
    return usage
  }
}

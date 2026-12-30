import Foundation

/// Compact, non-secret state the iPhone app writes after each refresh so its
/// home-screen, lock-screen and Live Activity surfaces never touch the
/// network or the pairing token themselves.
struct PhoneGlance: Codable, Equatable, Sendable {
  struct Working: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var preview: String?
  }

  struct Need: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var request: String
  }

  var serverName: String = "OpenCode"
  var needsYou: [Need] = []
  var working: [Working] = []
  var updatedAt: Date = .distantPast
  var connected: Bool = false

  var isClear: Bool { needsYou.isEmpty && working.isEmpty }

  var headline: String {
    if needsYou.count == 1 { return "1 needs you" }
    if needsYou.count > 1 { return "\(needsYou.count) need you" }
    if working.count == 1 { return "1 working" }
    if working.count > 1 { return "\(working.count) working" }
    return connected ? "All clear" : "Not connected"
  }

  static func build(from snapshot: WatchSnapshot, serverName: String, connected: Bool = true) -> PhoneGlance {
    let ordered = snapshot.snapshots.sorted(by: SnapshotService.ordering)
    var needs: [Need] = []
    var work: [Working] = []
    for item in ordered {
      if item.needsYou {
        let request = item.permissions.first?.summary ?? item.forms.first?.title ?? "Waiting for you"
        needs.append(Need(id: item.id, title: item.title, request: request))
      } else if item.state == .working {
        work.append(Working(id: item.id, title: item.title, preview: item.preview))
      }
    }
    return PhoneGlance(
      serverName: serverName,
      needsYou: needs,
      working: work,
      updatedAt: snapshot.savedAt,
      connected: connected
    )
  }

  static let demo = PhoneGlance(
    serverName: "Mikes-MacBook-Pro",
    needsYou: [Need(id: "ses_demo_1", title: "Upgrade billing API", request: "bash npm run build")],
    working: [
      Working(id: "ses_demo_2", title: "Watch complications", preview: "Compiling the widget extension and checking the timeline reload."),
      Working(id: "ses_demo_3", title: "CarPlay voice flow", preview: "Running swift test for the prompt router."),
    ],
    updatedAt: Date(),
    connected: true
  )
}

enum PhoneGlanceStore {
  static let appGroup = "group.com.freddymurrays.ocwatch"
  private static let key = "phone.glance.v1"

  private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

  static func save(_ glance: PhoneGlance) {
    guard let data = try? JSONEncoder().encode(glance) else { return }
    defaults?.set(data, forKey: key)
  }

  static func load() -> PhoneGlance {
    guard let data = defaults?.data(forKey: key),
          let glance = try? JSONDecoder().decode(PhoneGlance.self, from: data) else {
      return PhoneGlance()
    }
    return glance
  }

  static func clear() {
    defaults?.removeObject(forKey: key)
  }
}

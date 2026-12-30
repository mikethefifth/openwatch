import Foundation
#if canImport(ActivityKit)
import ActivityKit

/// Shared between the iPhone app (which starts and updates the activity) and
/// the widget extension (which draws it). Lives outside `Shared/` because the
/// Watch targets compile `Shared/` and watchOS has no ActivityKit.
struct SessionActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var needsYou: [PhoneGlance.Need] = []
    var working: [PhoneGlance.Working] = []
    var updatedAt: Date = .distantPast
    var connected: Bool = true
  }

  var serverName: String
}
#endif

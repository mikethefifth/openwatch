@preconcurrency import ActivityKit
import Foundation
import WidgetKit

/// Keeps one Live Activity in step with the latest glance: a single activity
/// while something is working or waiting, ended as soon as everything is clear.
@MainActor
enum LiveActivityController {
  static func sync(_ glance: PhoneGlance, enabled: Bool) async {
    let existing = Activity<SessionActivityAttributes>.activities
    let wants = enabled && glance.connected && !glance.isClear
    guard wants else {
      await end(existing)
      return
    }
    let state = SessionActivityAttributes.ContentState(
      needsYou: glance.needsYou,
      working: glance.working,
      updatedAt: glance.updatedAt,
      connected: glance.connected
    )
    let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(3 * 60))
    if let current = existing.first {
      await current.update(content)
      await end(Array(existing.dropFirst()))
      return
    }
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    do {
      _ = try Activity.request(
        attributes: SessionActivityAttributes(serverName: glance.serverName),
        content: content,
        pushType: nil
      )
    } catch {
      // The system refuses requests from the background or when Live
      // Activities are switched off; the next foreground refresh retries.
    }
  }

  static func endAll() async {
    await end(Activity<SessionActivityAttributes>.activities)
  }

  private static func end(_ activities: [Activity<SessionActivityAttributes>]) async {
    for activity in activities {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
  }
}

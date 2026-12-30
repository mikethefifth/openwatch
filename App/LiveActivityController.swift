@preconcurrency import ActivityKit
import Foundation
import WidgetKit

/// Keeps one Live Activity in step with the latest glance: a single activity
/// while something is working or waiting, ended as soon as everything is clear.
///
/// Activities are requested with `pushType: .token`, so ActivityKit also
/// hands out the APNs tokens needed to update (or start) the activity from a
/// server while the app is closed. See docs/phone-push.md.
@MainActor
enum LiveActivityController {
  static func sync(_ glance: PhoneGlance, enabled: Bool) async {
    let existing = Activity<SessionActivityAttributes>.activities
    for activity in existing { observe(activity) }
    let wants = enabled && glance.connected && !glance.isClear
    guard wants else {
      LiveActivityTokens.shared.prune(keeping: [])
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
      let activity = try Activity.request(
        attributes: SessionActivityAttributes(serverName: glance.serverName),
        content: content,
        pushType: .token
      )
      observe(activity)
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
      LiveActivityTokens.shared.removeActivity(activity.id)
      await activity.end(nil, dismissalPolicy: .immediate)
    }
  }

  // MARK: Push tokens

  /// Observes the push-to-start token and every existing activity's update
  /// token. Tokens arrive asynchronously and change when APNs rotates them.
  static func observePushTokens() {
    Task { await observeStartToken() }
    for activity in Activity<SessionActivityAttributes>.activities {
      observe(activity)
    }
  }

  private static func observe(_ activity: Activity<SessionActivityAttributes>) {
    let id = activity.id
    if let token = activity.pushToken {
      LiveActivityTokens.shared.setActivityToken(hex(token), for: id)
    }
    Task {
      for await token in activity.pushTokenUpdates {
        LiveActivityTokens.shared.setActivityToken(hex(token), for: id)
      }
    }
  }

  private static func observeStartToken() async {
    if let token = Activity<SessionActivityAttributes>.pushToStartToken {
      LiveActivityTokens.shared.setStartToken(hex(token))
    }
    for await token in Activity<SessionActivityAttributes>.pushToStartTokenUpdates {
      LiveActivityTokens.shared.setStartToken(hex(token))
    }
  }

  private static func hex(_ data: Data) -> String {
    data.map { String(format: "%02x", $0) }.joined()
  }
}

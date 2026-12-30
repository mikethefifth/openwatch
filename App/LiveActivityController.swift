@preconcurrency import ActivityKit
import Foundation
import WidgetKit

/// Keeps one Live Activity in step with the latest glance.
///
/// While anything is working or waiting, the activity is active and updated.
/// When everything finishes it does **not** vanish straight away: it switches
/// to the "All clear" state and lingers for `clearLinger` so there is time to
/// notice the result, then ends itself. A new run inside that window resumes
/// the same activity. Turning the setting off, unpairing or losing the server
/// still ends it immediately.
///
/// Activities are requested with `pushType: .token`, so ActivityKit also
/// hands out the APNs tokens needed to update (or start) the activity from a
/// server while the app is closed. See docs/phone-push.md.
@MainActor
enum LiveActivityController {
  /// How long the finished "All clear" card stays before it is dismissed.
  static let clearLinger: TimeInterval = 15 * 60
  private static var clearEndTask: Task<Void, Never>?

  static func sync(_ glance: PhoneGlance, enabled: Bool) async {
    let existing = Activity<SessionActivityAttributes>.activities
    for activity in existing { observe(activity) }
    LiveActivityTokens.shared.prune(keeping: Set(existing.map(\.id)))

    guard enabled, glance.connected else {
      cancelScheduledEnd()
      await end(existing)
      return
    }

    let state = SessionActivityAttributes.ContentState(
      needsYou: glance.needsYou,
      working: glance.working,
      updatedAt: glance.updatedAt,
      connected: glance.connected
    )

    if glance.isClear {
      guard let current = existing.first else { return }
      // Finished: show "All clear" and leave it up for a while instead of
      // dismissing it before anyone has seen the result.
      let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(clearLinger))
      await current.update(content)
      await end(Array(existing.dropFirst()))
      scheduleEnd(for: current, after: clearLinger)
      return
    }

    cancelScheduledEnd()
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
    cancelScheduledEnd()
    await end(Activity<SessionActivityAttributes>.activities)
  }

  private static func cancelScheduledEnd() {
    clearEndTask?.cancel()
    clearEndTask = nil
  }

  /// Ends the finished activity after its grace period, unless it has moved
  /// back to working or already ended in the meantime.
  private static func scheduleEnd(for activity: Activity<SessionActivityAttributes>, after delay: TimeInterval) {
    guard clearEndTask == nil else { return }
    let id = activity.id
    clearEndTask = Task { @MainActor in
      try? await Task.sleep(for: .seconds(delay))
      guard !Task.isCancelled else { return }
      clearEndTask = nil
      guard let current = Activity<SessionActivityAttributes>.activities.first(where: { $0.id == id }),
            current.content.state.needsYou.isEmpty,
            current.content.state.working.isEmpty else { return }
      LiveActivityTokens.shared.removeActivity(current.id)
      await current.end(nil, dismissalPolicy: .immediate)
    }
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

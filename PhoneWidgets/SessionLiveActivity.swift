import ActivityKit
import SwiftUI
import WidgetKit

/// One live activity while sessions are working or waiting. The layout is
/// deliberately quiet: a status kicker, one headline, and at most the single
/// thing that matters most. Counts come from the glance the phone writes; no
/// wordmark or timestamps compete with the state.
struct SessionLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: SessionActivityAttributes.self) { context in
      SessionActivityContent(context: context)
    } dynamicIsland: { context in
      let state = context.state
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          HStack(spacing: OWSpace.sm) {
            Image(systemName: SessionCopy.icon(state))
              .font(.system(size: 13, weight: .semibold))
              .foregroundStyle(SessionCopy.tint(state))
            Text(SessionCopy.headline(state))
              .font(OWType.rounded(.body, .semibold))
              .foregroundStyle(OWColor.textPrimary)
              .lineLimit(1)
          }
        }
        DynamicIslandExpandedRegion(.trailing) {
          if !context.attributes.serverName.isEmpty {
            Text(context.attributes.serverName)
              .font(OWType.text(.caption))
              .foregroundStyle(OWColor.textSecondary)
              .lineLimit(1)
          }
        }
        DynamicIslandExpandedRegion(.bottom) {
          ExpandedSummary(state: state)
        }
      } compactLeading: {
        Image(systemName: SessionCopy.icon(state))
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(SessionCopy.tint(state))
      } compactTrailing: {
        if let count = SessionCopy.compactCount(state) {
          Text(count)
            .font(OWType.rounded(.footnote, .bold))
            .foregroundStyle(SessionCopy.tint(state))
        }
      } minimal: {
        Image(systemName: SessionCopy.icon(state))
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(SessionCopy.tint(state))
      }
      .keylineTint(SessionCopy.tint(state))
      .widgetURL(SessionDeepLink.openCodeHandoff(sessionID: SessionCopy.focusID(state)))
    }
    // Also render a compact layout in the Apple Watch Smart Stack, where iOS
    // mirrors this Live Activity. Tapping it there launches the Watch app
    // (see WKSupportsLiveActivityLaunchAttributesTypes in project.yml).
    .supplementalActivityFamilies([.small])
  }
}

/// Wording and colour shared by every Live Activity surface, so the Lock
/// Screen, Dynamic Island and Watch Smart Stack always say the same thing.
enum SessionCopy {
  typealias State = SessionActivityAttributes.ContentState

  static func icon(_ state: State) -> String {
    if !state.needsYou.isEmpty { return "hand.raised.fill" }
    if state.working.isEmpty { return state.connected ? "checkmark" : "arrow.clockwise" }
    return "terminal.fill"
  }

  static func tint(_ state: State) -> Color {
    if !state.needsYou.isEmpty { return OWColor.accent }
    if state.working.isEmpty { return OWColor.textSecondary }
    return OWColor.success
  }

  static func kicker(_ state: State) -> String {
    if !state.needsYou.isEmpty { return "NEEDS YOU" }
    if !state.working.isEmpty { return "WORKING" }
    return state.connected ? "ALL CLEAR" : "OFFLINE"
  }

  static func headline(_ state: State) -> String {
    let needs = state.needsYou.count
    let working = state.working.count
    if needs == 1 { return "1 session needs you" }
    if needs > 1 { return "\(needs) sessions need you" }
    if working == 1 { return "1 session working" }
    if working > 1 { return "\(working) sessions working" }
    return state.connected ? "All clear" : "Reconnecting…"
  }

  /// The one line worth showing under the headline.
  static func detail(_ state: State) -> String? {
    if let need = state.needsYou.first { return "\(need.title) · \(need.request)" }
    if let work = state.working.first { return work.preview ?? work.title }
    return nil
  }

  static func compactCount(_ state: State) -> String? {
    if !state.needsYou.isEmpty { return "\(state.needsYou.count)" }
    if !state.working.isEmpty { return "\(state.working.count)" }
    return nil
  }

  static func focusID(_ state: State) -> String? {
    state.needsYou.first?.id ?? state.working.first?.id
  }
}

/// Chooses the Smart Stack layout when iOS mirrors the activity to Apple
/// Watch, and the Lock Screen layout everywhere else.
private struct SessionActivityContent: View {
  @Environment(\.activityFamily) private var activityFamily
  let context: ActivityViewContext<SessionActivityAttributes>

  var body: some View {
    if activityFamily == .small {
      SmartStackActivityView(context: context)
        .activityBackgroundTint(OWColor.canvas)
    } else {
      ActivityLockScreenView(context: context)
        .activityBackgroundTint(OWColor.canvas)
        .activitySystemActionForegroundColor(OWColor.textPrimary)
    }
  }
}

/// Compact Smart Stack card for Apple Watch.
private struct SmartStackActivityView: View {
  let context: ActivityViewContext<SessionActivityAttributes>

  private var state: SessionActivityAttributes.ContentState { context.state }

  var body: some View {
    HStack(alignment: .center, spacing: OWSpace.sm) {
      Image(systemName: SessionCopy.icon(state))
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(SessionCopy.tint(state))
        .frame(width: OWSpace.xl, height: OWSpace.xl)
      VStack(alignment: .leading, spacing: 0) {
        Text(SessionCopy.headline(state))
          .font(OWType.rounded(.body, .semibold))
          .foregroundStyle(OWColor.textPrimary)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
        if let detail = SessionCopy.detail(state) {
          Text(detail)
            .font(OWType.text(.caption))
            .foregroundStyle(OWColor.textSecondary)
            .lineLimit(1)
        }
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, OWSpace.sm)
    .padding(.vertical, OWSpace.xs)
    .widgetURL(deepLink)
    .accessibilityElement(children: .combine)
  }

  // Smart Stack on Apple Watch opens the Watch app directly, not the iPhone
  // handoff. See WKSupportsLiveActivityLaunchAttributesTypes.
  private var deepLink: URL? {
    if let id = SessionCopy.focusID(state) {
      return SessionDeepLink.watchSession(id)
    }
    return SessionDeepLink.watchHome()
  }
}

/// iPhone Lock Screen / StandBy card.
private struct ActivityLockScreenView: View {
  let context: ActivityViewContext<SessionActivityAttributes>

  private var state: SessionActivityAttributes.ContentState { context.state }

  var body: some View {
    VStack(alignment: .leading, spacing: OWSpace.sm) {
      HStack(spacing: OWSpace.xs) {
        Image(systemName: SessionCopy.icon(state))
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(SessionCopy.tint(state))
        Text(SessionCopy.kicker(state))
          .font(OWType.label)
          .tracking(OWType.labelTracking)
          .foregroundStyle(SessionCopy.tint(state))
        Spacer(minLength: OWSpace.sm)
        if !context.attributes.serverName.isEmpty {
          Text(context.attributes.serverName)
            .font(OWType.text(.caption))
            .foregroundStyle(OWColor.textTertiary)
            .lineLimit(1)
        }
      }

      Text(SessionCopy.headline(state))
        .font(OWType.rounded(.metric, .bold))
        .foregroundStyle(OWColor.textPrimary)
        .lineLimit(1)
        .minimumScaleFactor(0.72)

      if state.needsYou.isEmpty && state.working.isEmpty {
        Text(state.connected ? "Nothing running right now." : "Trying to reach \(context.attributes.serverName)…")
          .font(OWType.text(.footnote))
          .foregroundStyle(OWColor.textSecondary)
      } else if let need = state.needsYou.first {
        item(title: need.title, detail: need.request)
        if state.needsYou.count > 1 {
          Text("+\(state.needsYou.count - 1) more waiting")
            .font(OWType.text(.caption, .medium))
            .foregroundStyle(OWColor.accent)
        }
        if !state.working.isEmpty {
          Text(state.working.count == 1 ? "1 session still working" : "\(state.working.count) sessions still working")
            .font(OWType.text(.caption))
            .foregroundStyle(OWColor.textTertiary)
        }
      } else {
        workingRows
      }
    }
    .padding(.horizontal, OWSpace.lg)
    .padding(.vertical, OWSpace.lg)
    .frame(maxWidth: .infinity, alignment: .leading)
    .widgetURL(deepLink)
    .accessibilityElement(children: .combine)
  }

  private var workingRows: some View {
    VStack(alignment: .leading, spacing: OWSpace.sm) {
      ForEach(Array(state.working.prefix(2).enumerated()), id: \.element.id) { index, work in
        if index > 0 {
          Rectangle()
            .fill(Color.white.opacity(0.06))
            .frame(height: 1)
        }
        item(title: work.title, detail: work.preview ?? "Working…")
      }
      if state.working.count > 2 {
        Text("+\(state.working.count - 2) more working")
          .font(OWType.text(.caption, .medium))
          .foregroundStyle(OWColor.textSecondary)
      }
    }
  }

  /// One item: title on top, a single quieter line under it.
  private func item(title: String, detail: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title)
        .font(OWType.text(.body, .semibold))
        .foregroundStyle(OWColor.textPrimary)
        .lineLimit(1)
      Text(detail)
        .font(OWType.text(.footnote))
        .foregroundStyle(OWColor.textSecondary)
        .lineLimit(1)
    }
  }

  /// Phone Lock Screen / Dynamic Island tap: bounce through OpenWatch's URL
  /// handler, which opens the session in the OpenCode app.
  private var deepLink: URL? {
    SessionDeepLink.openCodeHandoff(sessionID: SessionCopy.focusID(state))
  }
}

/// The one item shown in the expanded Dynamic Island.
private struct ExpandedSummary: View {
  let state: SessionActivityAttributes.ContentState

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let need = state.needsYou.first {
        Text(need.title)
          .font(OWType.text(.footnote, .semibold))
          .foregroundStyle(OWColor.textPrimary)
          .lineLimit(1)
        Text(need.request)
          .font(OWType.text(.caption))
          .foregroundStyle(OWColor.textSecondary)
          .lineLimit(1)
        if state.needsYou.count > 1 {
          Text("+\(state.needsYou.count - 1) more waiting")
            .font(OWType.text(.caption, .medium))
            .foregroundStyle(OWColor.accent)
            .padding(.top, OWSpace.xs)
        }
      } else if let work = state.working.first {
        Text(work.title)
          .font(OWType.text(.footnote, .semibold))
          .foregroundStyle(OWColor.textPrimary)
          .lineLimit(1)
        Text(work.preview ?? "Working…")
          .font(OWType.text(.caption))
          .foregroundStyle(OWColor.textSecondary)
          .lineLimit(1)
        if state.working.count > 1 {
          Text("+\(state.working.count - 1) more working")
            .font(OWType.text(.caption, .medium))
            .foregroundStyle(OWColor.textSecondary)
            .padding(.top, OWSpace.xs)
        }
      } else {
        Text(state.connected ? "Nothing running right now." : "Reconnecting…")
          .font(OWType.text(.caption))
          .foregroundStyle(OWColor.textSecondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

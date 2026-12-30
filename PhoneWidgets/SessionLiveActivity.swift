import ActivityKit
import SwiftUI
import WidgetKit

struct SessionLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: SessionActivityAttributes.self) { context in
      SessionActivityContent(context: context)
    } dynamicIsland: { context in
      let state = context.state
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          HStack(spacing: OWSpace.sm) {
            Image(systemName: state.needsYou.isEmpty ? "terminal.fill" : "hand.raised.fill")
              .font(OWType.statusGlyph)
              .foregroundStyle(state.needsYou.isEmpty ? OWColor.success : OWColor.accent)
            Text(expandedHeadline(state))
              .font(OWType.rounded(.body, .semibold))
              .foregroundStyle(OWColor.textPrimary)
          }
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(context.attributes.serverName)
            .font(OWType.mono(.caption, .medium))
            .foregroundStyle(OWColor.textTertiary)
            .lineLimit(1)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: OWSpace.xs) {
            if let need = state.needsYou.first {
              islandRow(icon: "exclamationmark.triangle.fill", tint: OWColor.accent, title: need.title, detail: need.request)
            }
            ForEach(state.working.prefix(2)) { work in
              islandRow(icon: "circle.fill", tint: OWColor.success, title: work.title, detail: work.preview)
            }
            if state.needsYou.isEmpty && state.working.isEmpty {
              Text("Nothing running right now.")
                .font(OWType.text(.caption))
                .foregroundStyle(OWColor.textSecondary)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      } compactLeading: {
        Image(systemName: state.needsYou.isEmpty ? "terminal.fill" : "hand.raised.fill")
          .font(OWType.statusGlyph)
          .foregroundStyle(state.needsYou.isEmpty ? OWColor.success : OWColor.accent)
      } compactTrailing: {
        Text(state.needsYou.isEmpty ? "\(state.working.count)" : "\(state.needsYou.count)")
          .font(OWType.rounded(.footnote, .bold))
          .foregroundStyle(state.needsYou.isEmpty ? OWColor.textPrimary : OWColor.accent)
      } minimal: {
        Image(systemName: state.needsYou.isEmpty ? "terminal.fill" : "hand.raised.fill")
          .font(OWType.statusGlyph)
          .foregroundStyle(state.needsYou.isEmpty ? OWColor.success : OWColor.accent)
      }
      .keylineTint(state.needsYou.isEmpty ? OWColor.success : OWColor.accent)
    }
    // Also render a compact layout in the Apple Watch Smart Stack, where iOS
    // mirrors this Live Activity. Tapping it there launches the Watch app
    // (see WKSupportsLiveActivityLaunchAttributesTypes in project.yml).
    .supplementalActivityFamilies([.small])
  }

  private func expandedHeadline(_ state: SessionActivityAttributes.ContentState) -> String {
    if state.needsYou.count == 1 { return "1 needs you" }
    if state.needsYou.count > 1 { return "\(state.needsYou.count) need you" }
    return "\(state.working.count) working"
  }

  @ViewBuilder
  private func islandRow(icon: String, tint: Color, title: String, detail: String?) -> some View {
    HStack(alignment: .top, spacing: OWSpace.sm) {
      Image(systemName: icon)
        .font(.system(size: 8, weight: .bold))
        .foregroundStyle(tint)
        .padding(.top, OWSpace.xs)
      VStack(alignment: .leading, spacing: 0) {
        Text(title)
          .font(OWType.text(.caption, .semibold))
          .foregroundStyle(OWColor.textPrimary)
          .lineLimit(1)
        if let detail, !detail.isEmpty {
          Text(detail)
            .font(OWType.text(.caption))
            .foregroundStyle(OWColor.textSecondary)
            .lineLimit(1)
        }
      }
    }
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
      ZStack {
        Circle()
          .fill((state.needsYou.isEmpty ? OWColor.success : OWColor.accent).opacity(0.18))
          .frame(width: 34, height: 34)
        Image(systemName: state.needsYou.isEmpty ? "terminal.fill" : "hand.raised.fill")
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(state.needsYou.isEmpty ? OWColor.success : OWColor.accent)
      }
      VStack(alignment: .leading, spacing: 1) {
        Text(headline)
          .font(OWType.rounded(.body, .semibold))
          .foregroundStyle(OWColor.textPrimary)
          .lineLimit(1)
        if let detail {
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

  private var headline: String {
    if state.needsYou.count == 1 { return "1 needs you" }
    if state.needsYou.count > 1 { return "\(state.needsYou.count) need you" }
    if state.working.isEmpty { return "All clear" }
    if state.working.count == 1 { return "1 working" }
    return "\(state.working.count) working"
  }

  private var detail: String? {
    if let need = state.needsYou.first { return "\(need.title) · \(need.request)" }
    if let work = state.working.first { return work.title }
    return nil
  }

  private var deepLink: URL? {
    if let id = state.needsYou.first?.id ?? state.working.first?.id {
      return URL(string: "ocwatch://session/\(id)")
    }
    return URL(string: "ocwatch://home")
  }
}

private struct ActivityLockScreenView: View {
  let context: ActivityViewContext<SessionActivityAttributes>

  private var state: SessionActivityAttributes.ContentState { context.state }

  var body: some View {
    VStack(alignment: .leading, spacing: OWSpace.md) {
      HStack(spacing: OWSpace.xs) {
        Text(">_")
          .font(OWType.glyph)
          .foregroundStyle(OWColor.accent)
        Text("OPENWATCH")
          .font(OWType.label)
          .tracking(OWType.labelTracking)
          .foregroundStyle(OWColor.accent)
        Spacer()
        Text(context.attributes.serverName)
          .font(OWType.mono(.caption, .medium))
          .foregroundStyle(OWColor.textTertiary)
          .lineLimit(1)
      }

      if state.needsYou.isEmpty && state.working.isEmpty {
        Text(state.connected ? "All clear" : "Reconnecting…")
          .font(OWType.rounded(.title, .bold))
          .foregroundStyle(OWColor.textPrimary)
      } else {
        HStack(alignment: .firstTextBaseline, spacing: OWSpace.sm) {
          Text(headline)
            .font(OWType.rounded(.metric, .bold))
            .foregroundStyle(state.needsYou.isEmpty ? OWColor.textPrimary : OWColor.accent)
          Spacer()
          Text("Updated \(state.updatedAt, style: .relative)")
            .font(OWType.text(.caption))
            .foregroundStyle(OWColor.textTertiary)
        }

        VStack(alignment: .leading, spacing: OWSpace.sm) {
          ForEach(state.needsYou.prefix(2)) { need in
            row(icon: "exclamationmark.triangle.fill", tint: OWColor.accent, title: need.title, detail: need.request)
          }
          ForEach(state.working.prefix(state.needsYou.isEmpty ? 3 : 2)) { work in
            row(icon: "circle.fill", tint: OWColor.success, title: work.title, detail: work.preview ?? "Working…")
          }
          if state.needsYou.count + state.working.count > 4 {
            Text("+\(state.needsYou.count + state.working.count - 4) more")
              .font(OWType.text(.caption, .medium))
              .foregroundStyle(OWColor.textSecondary)
          }
        }
      }
    }
    .padding(.horizontal, OWSpace.lg)
    .padding(.vertical, OWSpace.md)
    .frame(maxWidth: .infinity, alignment: .leading)
    .widgetURL(deepLink)
    .accessibilityElement(children: .combine)
  }

  private var deepLink: URL? {
    if let id = state.needsYou.first?.id ?? state.working.first?.id {
      return URL(string: "ocwatch://session/\(id)")
    }
    return URL(string: "ocwatch://home")
  }

  private var headline: String {
    if state.needsYou.count == 1 { return "1 needs you" }
    if state.needsYou.count > 1 { return "\(state.needsYou.count) need you" }
    if state.working.count == 1 { return "1 working" }
    return "\(state.working.count) working"
  }

  private func row(icon: String, tint: Color, title: String, detail: String) -> some View {
    HStack(alignment: .top, spacing: OWSpace.sm) {
      Image(systemName: icon)
        .font(.system(size: 8, weight: .bold))
        .foregroundStyle(tint)
        .padding(.top, OWSpace.xs)
      VStack(alignment: .leading, spacing: 0) {
        Text(title)
          .font(OWType.text(.footnote, .semibold))
          .foregroundStyle(OWColor.textPrimary)
          .lineLimit(1)
        Text(detail)
          .font(OWType.text(.caption))
          .foregroundStyle(OWColor.textSecondary)
          .lineLimit(1)
      }
    }
  }
}

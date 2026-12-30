@preconcurrency import ActivityKit
import SwiftUI
import WidgetKit

struct SessionLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: SessionActivityAttributes.self) { context in
      ActivityLockScreenView(context: context)
        .activityBackgroundTint(WidgetPalette.canvas)
        .activitySystemActionForegroundColor(WidgetPalette.text)
    } dynamicIsland: { context in
      let state = context.state
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          HStack(spacing: 6) {
            Image(systemName: state.needsYou.isEmpty ? "terminal.fill" : "hand.raised.fill")
              .font(.system(size: 14, weight: .semibold))
              .foregroundStyle(state.needsYou.isEmpty ? WidgetPalette.ok : WidgetPalette.accent)
            Text(state.needsYou.isEmpty ? "\(state.working.count) working" : "\(state.needsYou.count) need you")
              .font(.system(size: 15, weight: .semibold, design: .rounded))
              .foregroundStyle(WidgetPalette.text)
          }
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(context.attributes.serverName)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(WidgetPalette.dim)
            .lineLimit(1)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 5) {
            if let need = state.needsYou.first {
              islandRow(icon: "exclamationmark.triangle.fill", tint: WidgetPalette.accent, title: need.title, detail: need.request)
            }
            ForEach(state.working.prefix(2)) { work in
              islandRow(icon: "circle.fill", tint: WidgetPalette.ok, title: work.title, detail: work.preview)
            }
            if state.needsYou.isEmpty && state.working.isEmpty {
              Text("Nothing running right now.")
                .font(.system(size: 12))
                .foregroundStyle(WidgetPalette.weak)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      } compactLeading: {
        Image(systemName: state.needsYou.isEmpty ? "terminal.fill" : "hand.raised.fill")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(state.needsYou.isEmpty ? WidgetPalette.ok : WidgetPalette.accent)
      } compactTrailing: {
        Text(state.needsYou.isEmpty ? "\(state.working.count)" : "\(state.needsYou.count)")
          .font(.system(size: 14, weight: .bold, design: .rounded))
          .foregroundStyle(state.needsYou.isEmpty ? WidgetPalette.text : WidgetPalette.accent)
      } minimal: {
        Image(systemName: state.needsYou.isEmpty ? "terminal.fill" : "hand.raised.fill")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(state.needsYou.isEmpty ? WidgetPalette.ok : WidgetPalette.accent)
      }
      .keylineTint(state.needsYou.isEmpty ? WidgetPalette.ok : WidgetPalette.accent)
    }
  }

  @ViewBuilder
  private func islandRow(icon: String, tint: Color, title: String, detail: String?) -> some View {
    HStack(alignment: .top, spacing: 7) {
      Image(systemName: icon)
        .font(.system(size: 8, weight: .bold))
        .foregroundStyle(tint)
        .padding(.top, 3)
      VStack(alignment: .leading, spacing: 0) {
        Text(title)
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(WidgetPalette.text)
          .lineLimit(1)
        if let detail, !detail.isEmpty {
          Text(detail)
            .font(.system(size: 11))
            .foregroundStyle(WidgetPalette.weak)
            .lineLimit(1)
        }
      }
    }
  }
}

private struct ActivityLockScreenView: View {
  let context: ActivityViewContext<SessionActivityAttributes>

  private var state: SessionActivityAttributes.ContentState { context.state }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 6) {
        Text(">_")
          .font(.system(size: 14, weight: .heavy, design: .monospaced))
          .foregroundStyle(WidgetPalette.accent)
        Text("OPENWATCH")
          .font(.system(size: 10, weight: .semibold, design: .monospaced))
          .tracking(1.2)
          .foregroundStyle(WidgetPalette.accent)
        Spacer()
        Text(context.attributes.serverName)
          .font(.system(size: 10, weight: .medium, design: .monospaced))
          .foregroundStyle(WidgetPalette.dim)
          .lineLimit(1)
      }

      if state.needsYou.isEmpty && state.working.isEmpty {
        Text(state.connected ? "All clear" : "Reconnecting…")
          .font(.system(size: 18, weight: .bold, design: .rounded))
          .foregroundStyle(WidgetPalette.text)
      } else {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(headline)
            .font(.system(size: 20, weight: .bold, design: .rounded))
            .foregroundStyle(state.needsYou.isEmpty ? WidgetPalette.text : WidgetPalette.accent)
          Spacer()
          Text("Updated \(state.updatedAt, style: .relative)")
            .font(.system(size: 10))
            .foregroundStyle(WidgetPalette.dim)
        }

        VStack(alignment: .leading, spacing: 8) {
          ForEach(state.needsYou.prefix(2)) { need in
            row(icon: "exclamationmark.triangle.fill", tint: WidgetPalette.accent, title: need.title, detail: need.request)
          }
          ForEach(state.working.prefix(state.needsYou.isEmpty ? 3 : 2)) { work in
            row(icon: "circle.fill", tint: WidgetPalette.ok, title: work.title, detail: work.preview ?? "Working…")
          }
          if state.needsYou.count + state.working.count > 4 {
            Text("+\(state.needsYou.count + state.working.count - 4) more")
              .font(.system(size: 11, weight: .medium))
              .foregroundStyle(WidgetPalette.weak)
          }
        }
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 12)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var headline: String {
    if state.needsYou.count == 1 { return "1 needs you" }
    if state.needsYou.count > 1 { return "\(state.needsYou.count) need you" }
    if state.working.count == 1 { return "1 working" }
    return "\(state.working.count) working"
  }

  private func row(icon: String, tint: Color, title: String, detail: String) -> some View {
    HStack(alignment: .top, spacing: 8) {
      Image(systemName: icon)
        .font(.system(size: 8, weight: .bold))
        .foregroundStyle(tint)
        .padding(.top, 4)
      VStack(alignment: .leading, spacing: 1) {
        Text(title)
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(WidgetPalette.text)
          .lineLimit(1)
        Text(detail)
          .font(.system(size: 11))
          .foregroundStyle(WidgetPalette.weak)
          .lineLimit(1)
      }
    }
  }
}

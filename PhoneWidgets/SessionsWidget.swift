import SwiftUI
import WidgetKit

struct GlanceEntry: TimelineEntry {
  var date: Date
  var glance: PhoneGlance
}

struct GlanceProvider: TimelineProvider {
  func placeholder(in context: Context) -> GlanceEntry {
    GlanceEntry(date: Date(), glance: .demo)
  }

  func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
    completion(GlanceEntry(date: Date(), glance: context.isPreview ? .demo : PhoneGlanceStore.load()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
    // The phone app reloads timelines after every poll; until then this is
    // only a cached glance, so the widget never wakes the network itself.
    let entry = GlanceEntry(date: Date(), glance: PhoneGlanceStore.load())
    completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(5 * 60))))
  }
}

struct SessionsWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "OpenCodeSessions", provider: GlanceProvider()) { entry in
      SessionsWidgetView(entry: entry)
        .containerBackground(for: .widget) { WidgetPalette.canvas }
    }
    .configurationDisplayName("OpenCode")
    .description("Sessions working or waiting for you.")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
  }
}

struct SessionsWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: GlanceEntry

  private var glance: PhoneGlance { entry.glance }

  var body: some View {
    Group {
      switch family {
      case .accessoryInline:
        Text("OpenCode: \(glance.headline)")
      case .accessoryCircular:
        circular
      case .accessoryRectangular:
        rectangular
      case .systemMedium:
        medium
      default:
        small
      }
    }
  }

  // MARK: Home screen

  private var small: some View {
    VStack(alignment: .leading, spacing: 6) {
      header
      Spacer(minLength: 0)
      Text(glance.headline)
        .font(.system(size: glance.needsYou.isEmpty ? 22 : 24, weight: .bold, design: .rounded))
        .foregroundStyle(glance.needsYou.isEmpty ? WidgetPalette.text : WidgetPalette.accent)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      if let need = glance.needsYou.first {
        Text(need.title)
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(WidgetPalette.text)
          .lineLimit(1)
        Text(need.request)
          .font(.system(size: 11))
          .foregroundStyle(WidgetPalette.weak)
          .lineLimit(2)
      } else if let work = glance.working.first {
        Text(work.title)
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(WidgetPalette.text)
          .lineLimit(1)
        Text(work.preview ?? "Working…")
          .font(.system(size: 11))
          .foregroundStyle(WidgetPalette.weak)
          .lineLimit(2)
      } else {
        Text(glance.connected ? "Nothing running right now." : "Open OpenWatch to reconnect.")
          .font(.system(size: 11))
          .foregroundStyle(WidgetPalette.weak)
          .lineLimit(2)
      }
      footer
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private var medium: some View {
    HStack(alignment: .top, spacing: 14) {
      VStack(alignment: .leading, spacing: 6) {
        header
        Spacer(minLength: 0)
        Text(glance.headline)
          .font(.system(size: 24, weight: .bold, design: .rounded))
          .foregroundStyle(glance.needsYou.isEmpty ? WidgetPalette.text : WidgetPalette.accent)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
        Text(glance.serverName)
          .font(.system(size: 11, weight: .medium, design: .monospaced))
          .foregroundStyle(WidgetPalette.dim)
          .lineLimit(1)
        footer
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

      VStack(alignment: .leading, spacing: 7) {
        let rows = Array((glance.needsYou.map { Row(id: $0.id, title: $0.title, detail: $0.request, badge: "!", tint: WidgetPalette.accent) }
          + glance.working.map { Row(id: $0.id, title: $0.title, detail: $0.preview, badge: nil, tint: WidgetPalette.ok) }).prefix(3))
        if rows.isEmpty {
          Text(glance.connected ? "All clear" : "Not connected")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(WidgetPalette.weak)
        } else {
          ForEach(rows) { row in
            HStack(alignment: .top, spacing: 6) {
              Circle()
                .fill(row.tint)
                .frame(width: 6, height: 6)
                .padding(.top, 4)
              VStack(alignment: .leading, spacing: 0) {
                Text(row.title)
                  .font(.system(size: 12, weight: .semibold))
                  .foregroundStyle(WidgetPalette.text)
                  .lineLimit(1)
                if let detail = row.detail, !detail.isEmpty {
                  Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(WidgetPalette.weak)
                    .lineLimit(1)
                }
              }
            }
          }
        }
        Spacer(minLength: 0)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private struct Row: Identifiable {
    var id: String
    var title: String
    var detail: String?
    var badge: String?
    var tint: Color
  }

  private var header: some View {
    HStack(spacing: 5) {
      Text(">_")
        .font(.system(size: 13, weight: .heavy, design: .monospaced))
        .foregroundStyle(WidgetPalette.accent)
      Text("OPENWATCH")
        .font(.system(size: 10, weight: .semibold, design: .monospaced))
        .tracking(1.2)
        .foregroundStyle(WidgetPalette.accent)
    }
  }

  private var footer: some View {
    Text(glance.updatedAt == .distantPast ? "Never refreshed" : "Updated \(glance.updatedAt, style: .relative)")
      .font(.system(size: 10))
      .foregroundStyle(WidgetPalette.dim)
      .lineLimit(1)
  }

  // MARK: Lock screen

  private var circular: some View {
    ZStack {
      AccessoryWidgetBackground()
      VStack(spacing: 0) {
        Image(systemName: glance.needsYou.isEmpty ? "terminal.fill" : "hand.raised.fill")
          .font(.system(size: 11, weight: .semibold))
        Text(circularCount)
          .font(.system(size: 16, weight: .bold, design: .rounded))
      }
      .foregroundStyle(glance.needsYou.isEmpty ? WidgetPalette.ok : WidgetPalette.accent)
    }
    .widgetAccentable()
  }

  private var circularCount: String {
    if !glance.needsYou.isEmpty { return "\(glance.needsYou.count)" }
    if !glance.working.isEmpty { return "\(glance.working.count)" }
    return glance.connected ? "OK" : "—"
  }

  private var rectangular: some View {
    VStack(alignment: .leading, spacing: 1) {
      HStack(spacing: 3) {
        Image(systemName: "terminal.fill").font(.system(size: 9))
        Text("OPENCODE").font(.system(size: 9, weight: .semibold, design: .monospaced))
      }
      .foregroundStyle(WidgetPalette.accent)
      .widgetAccentable()

      Text(glance.headline)
        .font(.system(size: 15, weight: .semibold, design: .rounded))
        .foregroundStyle(glance.needsYou.isEmpty ? WidgetPalette.text : WidgetPalette.accent)
        .lineLimit(1)

      if let need = glance.needsYou.first {
        Text(need.request)
          .font(.system(size: 11))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      } else if let work = glance.working.first {
        Text(work.title)
          .font(.system(size: 11))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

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
        .containerBackground(for: .widget) { OWColor.canvas }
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
    .widgetURL(deepLink)
  }

  /// Tapping the widget opens the session that most needs attention, or the
  /// newest working one.
  private var deepLink: URL? {
    if let id = glance.needsYou.first?.id ?? glance.working.first?.id {
      return URL(string: "ocwatch://session/\(id)")
    }
    return URL(string: "ocwatch://home")
  }

  // MARK: Home screen

  private var small: some View {
    VStack(alignment: .leading, spacing: OWSpace.sm) {
      header
      Spacer(minLength: 0)
      headline
      if let need = glance.needsYou.first {
        item(title: need.title, detail: need.request)
      } else if let work = glance.working.first {
        item(title: work.title, detail: work.preview ?? "Working…")
      } else {
        Text(glance.connected ? "Nothing running right now." : "Open OpenWatch to reconnect.")
          .font(OWType.text(.footnote))
          .foregroundStyle(OWColor.textSecondary)
          .lineLimit(2)
      }
      footer
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  private var medium: some View {
    HStack(alignment: .top, spacing: OWSpace.lg) {
      VStack(alignment: .leading, spacing: OWSpace.sm) {
        header
        Spacer(minLength: 0)
        headline
        Text(glance.serverName)
          .font(OWType.mono(.caption, .medium))
          .foregroundStyle(OWColor.textTertiary)
          .lineLimit(1)
        footer
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

      VStack(alignment: .leading, spacing: OWSpace.sm) {
        let rows = Array((glance.needsYou.map { Row(id: $0.id, title: $0.title, detail: $0.request, icon: "hand.raised.fill", tint: OWColor.accent) }
          + glance.working.map { Row(id: $0.id, title: $0.title, detail: $0.preview, icon: "terminal.fill", tint: OWColor.success) }).prefix(3))
        if rows.isEmpty {
          Text(glance.connected ? "All clear" : "Not connected")
            .font(OWType.text(.footnote, .medium))
            .foregroundStyle(OWColor.textSecondary)
        } else {
          ForEach(rows) { row in
            HStack(alignment: .top, spacing: OWSpace.sm) {
              Image(systemName: row.icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(row.tint)
                .frame(width: 12, alignment: .leading)
                .padding(.top, 1)
              VStack(alignment: .leading, spacing: 0) {
                Text(row.title)
                  .font(OWType.text(.footnote, .semibold))
                  .foregroundStyle(OWColor.textPrimary)
                  .lineLimit(1)
                if let detail = row.detail, !detail.isEmpty {
                  Text(detail)
                    .font(OWType.text(.caption))
                    .foregroundStyle(OWColor.textSecondary)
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
    .accessibilityElement(children: .combine)
  }

  private struct Row: Identifiable {
    var id: String
    var title: String
    var detail: String?
    var icon: String
    var tint: Color
  }

  private var headline: some View {
    Text(glance.headline)
      .font(OWType.rounded(.metric, .bold))
      .foregroundStyle(glance.needsYou.isEmpty ? OWColor.textPrimary : OWColor.accent)
      .lineLimit(1)
      .minimumScaleFactor(0.7)
  }

  private func item(title: String, detail: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title)
        .font(OWType.text(.body, .semibold))
        .foregroundStyle(OWColor.textPrimary)
        .lineLimit(1)
      Text(detail)
        .font(OWType.text(.caption))
        .foregroundStyle(OWColor.textSecondary)
        .lineLimit(2)
    }
  }

  private var header: some View {
    HStack(spacing: OWSpace.xs) {
      Text(">_")
        .font(OWType.glyph)
        .foregroundStyle(OWColor.accent)
      Text("OPENWATCH")
        .font(OWType.label)
        .tracking(OWType.labelTracking)
        .foregroundStyle(OWColor.accent)
    }
  }

  private var footer: some View {
    Text(glance.updatedAt == .distantPast ? "Never refreshed" : "Updated \(glance.updatedAt, style: .relative)")
      .font(OWType.text(.caption))
      .foregroundStyle(OWColor.textTertiary)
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
          .font(OWType.rounded(.title, .bold))
      }
      .foregroundStyle(glance.needsYou.isEmpty ? OWColor.success : OWColor.accent)
    }
    .widgetAccentable()
    .accessibilityLabel("OpenCode: \(glance.headline)")
  }

  private var circularCount: String {
    if !glance.needsYou.isEmpty { return "\(glance.needsYou.count)" }
    if !glance.working.isEmpty { return "\(glance.working.count)" }
    return glance.connected ? "OK" : "—"
  }

  private var rectangular: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: OWSpace.xs) {
        Image(systemName: "terminal.fill").font(.system(size: 9))
        Text("OPENCODE").font(OWType.label).tracking(OWType.labelTracking)
      }
      .foregroundStyle(OWColor.accent)
      .widgetAccentable()

      Text(glance.headline)
        .font(OWType.rounded(.body, .semibold))
        .foregroundStyle(glance.needsYou.isEmpty ? OWColor.textPrimary : OWColor.accent)
        .lineLimit(1)

      if let need = glance.needsYou.first {
        Text(need.request)
          .font(OWType.text(.caption))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      } else if let work = glance.working.first {
        Text(work.title)
          .font(OWType.text(.caption))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

import SwiftUI
@preconcurrency import WidgetKit

struct WatchUsageEntry: TimelineEntry {
  var date: Date
  var usage: WatchUsage?
}

struct WatchUsageProvider: TimelineProvider {
  private static let sample = WatchUsage(
    windowUsedUSD: 1.25,
    windowLimitUSD: 4.0,
    windowResetsAt: Date().addingTimeInterval(3 * 3600),
    monthlyFraction: 0.383,
    monthlyRemainingUSD: 12.34,
    monthlyGrantUSD: 20.0,
    monthlyResetsAt: Date().addingTimeInterval(11 * 86400),
    hasPass: true,
    updatedAt: Date()
  )

  func placeholder(in context: Context) -> WatchUsageEntry {
    WatchUsageEntry(date: Date(), usage: Self.sample)
  }

  func getSnapshot(in context: Context, completion: @escaping (WatchUsageEntry) -> Void) {
    completion(WatchUsageEntry(date: Date(), usage: context.isPreview ? Self.sample : WidgetBridge.usage()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<WatchUsageEntry>) -> Void) {
    // Cache only: the iPhone sends fresh numbers over WatchConnectivity and
    // reloads timelines. The complication itself makes no network calls and
    // never holds the Vercel key.
    let entry = WatchUsageEntry(date: Date(), usage: WidgetBridge.usage())
    completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(15 * 60))))
  }
}

/// The Token Pass complication, fed by the Watch app group. One metric at a
/// glance: a single thick ring in a circular slot, a curved exterior gauge in
/// a corner (like the temperature complication), and text in the wider slots.
/// A separate complication from the sessions one so both can sit on the face.
struct TokenPassWatchWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "OCWatchTokenPass", provider: WatchUsageProvider()) { entry in
      TokenPassWatchView(entry: entry)
        .containerBackground(for: .widget) { Color(red: 0.07, green: 0.07, blue: 0.07) }
    }
    .configurationDisplayName("Token Pass")
    .description("Vercel Token Pass: 5-hour window and monthly allowance.")
    .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
  }
}

struct TokenPassWatchView: View {
  @Environment(\.widgetFamily) private var family
  let entry: WatchUsageEntry

  private var accent: Color { Color(hex: AccentTheme.hex) }
  private let ok = Color(red: 0.56, green: 0.85, blue: 0.60)
  private let warn = Color(red: 0.96, green: 0.77, blue: 0.26)
  private let danger = Color(red: 1.0, green: 0.45, blue: 0.42)
  private var usage: WatchUsage? { entry.usage }
  private var windowFraction: Double? { usage?.windowFraction }
  private var monthlyFraction: Double? { usage?.monthlyFraction }
  private var primary: Double? { windowFraction ?? monthlyFraction }

  /// One simple state colour instead of a gradient: green while there is
  /// room, amber from 70%, red at 90%+ — the same thresholds as the phone.
  private func meterColor(_ fraction: Double) -> Color {
    if fraction >= 0.9 { return danger }
    if fraction >= 0.7 { return warn }
    return ok
  }

  private var metricLabel: String {
    windowFraction == nil ? "mo" : "5h"
  }

  var body: some View {
    Group {
      switch family {
      case .accessoryInline:
        inline
      case .accessoryCircular:
        circular
      case .accessoryCorner:
        corner
      default:
        rectangular
      }
    }
    .widgetURL(URL(string: "ocwatch://home"))
  }

  // MARK: Families

  /// Circular: the ring is the monthly allowance (the overall limit) and the
  /// centre number is the 5-hour window percentage. Each metric appears once:
  /// month as the ring, window as the figure. Token Pass Plus has no window,
  /// so the figure falls back to the monthly percentage.
  private var circular: some View {
    ZStack {
      AccessoryWidgetBackground()
      if let arc = monthlyFraction ?? primary {
        let progress = min(1, max(0, arc))
        let center = windowFraction ?? monthlyFraction
        ZStack {
          Circle()
            .stroke(Color.primary.opacity(0.18), lineWidth: 5)
            .padding(4)
          Circle()
            .trim(from: 0, to: progress > 0 ? max(0.04, progress) : 0)
            .stroke(meterColor(arc), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .padding(4)
          VStack(spacing: -1) {
            Text(center.map { percent($0) } ?? "—")
              .font(.system(size: 12, weight: .bold, design: .rounded))
              .minimumScaleFactor(0.7)
              .lineLimit(1)
            Text(metricLabel)
              .font(.system(size: 8, weight: .semibold, design: .rounded))
              .opacity(0.7)
          }
          .padding(6)
        }
      } else {
        Image(systemName: "bolt.fill")
          .font(.system(size: 17, weight: .bold))
      }
    }
    .widgetAccentable()
    .accessibilityLabel(accessibilityText)
  }

  /// Corner: the exterior curved gauge is the monthly allowance (the same
  /// slot a temperature complication fills) and the inner circle carries only
  /// the 5-hour window percentage. Each metric appears once: month on the
  /// curve, window as the number. Plus has no window, so the number falls back
  /// to the monthly percentage.
  private var corner: some View {
    let arc = monthlyFraction ?? primary
    let center = windowFraction ?? monthlyFraction
    return ZStack {
      AccessoryWidgetBackground()
      if let center {
        VStack(spacing: -1) {
          Text(percent(center))
            .font(.system(size: 14, weight: .bold, design: .rounded))
            .minimumScaleFactor(0.7)
            .lineLimit(1)
          Text(metricLabel)
            .font(.system(size: 8, weight: .semibold, design: .rounded))
            .opacity(0.7)
        }
      } else {
        Image(systemName: "bolt.fill")
          .font(.system(size: 16, weight: .bold))
      }
    }
    .widgetLabel {
      Gauge(value: Double(min(1, max(0, arc ?? 0))), in: 0...1) {
        Text("Monthly")
      } currentValueLabel: {
        Text(arc.map { percent($0) } ?? "—")
      }
      .tint(arc.map(meterColor) ?? .primary)
    }
    .accessibilityLabel(accessibilityText)
  }

  private var rectangular: some View {
    VStack(alignment: .leading, spacing: 1) {
      HStack(spacing: 3) {
        Image(systemName: "bolt.fill").font(.system(size: 9))
        Text("TOKEN PASS").font(.system(size: 9, weight: .semibold, design: .monospaced))
      }
      .foregroundStyle(accent)
      .widgetAccentable()
      if let usage {
        if let window = usage.windowFraction {
          Text("5h \(percent(window))\(resetSuffix(usage.windowResetsAt))")
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .lineLimit(1)
        }
        if let monthly = usage.monthlyFraction {
          Text("mo \(percent(monthly)) · \(money(usage.monthlyRemainingUSD)) left")
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        } else if usage.hasPass, let remaining = usage.monthlyRemainingUSD {
          Text("\(money(remaining)) left")
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        } else {
          Text("No usage yet")
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      } else {
        Text("No usage yet")
          .font(.system(size: 15, weight: .semibold, design: .rounded))
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var inline: some View {
    if let window = windowFraction, let monthly = monthlyFraction {
      return Text("Token Pass 5h \(percent(window)) · mo \(percent(monthly))")
    }
    if let monthly = monthlyFraction {
      return Text("Token Pass \(percent(monthly)) of monthly")
    }
    return Text(usage == nil ? "Token Pass · open iPhone app" : "Token Pass")
  }

  // MARK: Formatting

  private func percent(_ value: Double) -> String {
    "\(Int((value * 100).rounded()))%"
  }

  private func money(_ value: Double?) -> String {
    guard let value else { return "—" }
    return String(format: "$%.2f", value)
  }

  private func resetSuffix(_ date: Date?) -> String {
    guard let date else { return "" }
    let seconds = date.timeIntervalSinceNow
    if seconds <= 0 { return " · now" }
    if seconds >= 48 * 3600 { return " · \(Int((seconds / 86400).rounded(.up)))d" }
    if seconds >= 3600 { return " · \(Int((seconds / 3600).rounded(.up)))h" }
    return " · \(max(1, Int((seconds / 60).rounded(.up))))m"
  }

  private var accessibilityText: String {
    if let window = windowFraction, let monthly = monthlyFraction {
      return "Token Pass: 5-hour window \(percent(window)) used, monthly \(percent(monthly)) used"
    }
    if let fraction = primary {
      return "Token Pass \(percent(fraction)) used"
    }
    return "Token Pass not connected"
  }
}

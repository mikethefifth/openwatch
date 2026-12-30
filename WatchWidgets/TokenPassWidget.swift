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

/// The Token Pass complication: the same activity-style rings as the iPhone
/// widget, fed by the Watch app group. A separate complication from the
/// sessions one so both can sit on the watch face.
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
  private var usage: WatchUsage? { entry.usage }
  private var windowFraction: Double? { usage?.windowFraction }
  private var monthlyFraction: Double? { usage?.monthlyFraction }
  private var primary: Double? { windowFraction ?? monthlyFraction }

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

  private var circular: some View {
    ZStack {
      AccessoryWidgetBackground()
      if let window = windowFraction {
        ZStack {
          if let monthly = monthlyFraction {
            Circle().stroke(Color.primary.opacity(0.18), lineWidth: 3.5).padding(4)
            Circle()
              .trim(from: 0, to: max(0.03, min(1, monthly)))
              .stroke(Color.primary, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
              .rotationEffect(.degrees(-90))
              .padding(4)
          }
          Circle().stroke(Color.primary.opacity(0.14), lineWidth: 3).padding(monthlyFraction == nil ? 4 : 11)
          Circle()
            .trim(from: 0, to: max(0.03, min(1, window)))
            .stroke(Color.primary.opacity(monthlyFraction == nil ? 1 : 0.65), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .padding(monthlyFraction == nil ? 4 : 11)
          Text(percent(window))
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .minimumScaleFactor(0.7)
            .lineLimit(1)
            .padding(12)
        }
      } else if let monthly = monthlyFraction {
        Gauge(value: min(1, max(0, monthly))) {
          Image(systemName: "bolt.fill")
        } currentValueLabel: {
          Text(percent(monthly))
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .minimumScaleFactor(0.7)
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(accent)
      } else {
        Image(systemName: "bolt.fill").font(.system(size: 15, weight: .bold))
      }
    }
    .widgetAccentable()
    .accessibilityLabel(accessibilityText)
  }

  private var corner: some View {
    Gauge(value: Double(min(1, max(0, primary ?? 0))), in: 0...1) {
      Image(systemName: "bolt.fill")
    } currentValueLabel: {
      Text(primary.map { percent($0) } ?? "—")
        .font(.system(size: 12, weight: .bold, design: .rounded))
        .minimumScaleFactor(0.7)
    }
    .gaugeStyle(.accessoryCircular)
    .tint(accent)
    .widgetCurvesContent()
    .widgetLabel {
      Text(usage == nil ? "Token Pass" : "5h \(primary.map { percent($0) } ?? "—")")
    }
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

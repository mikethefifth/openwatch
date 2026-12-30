import SwiftUI
import WidgetKit

struct UsageEntry: TimelineEntry {
  var date: Date
  var usage: VercelUsage?
}

struct UsageProvider: TimelineProvider {
  func placeholder(in context: Context) -> UsageEntry {
    UsageEntry(date: Date(), usage: .demo)
  }

  func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
    completion(UsageEntry(date: Date(), usage: context.isPreview ? .demo : VercelUsageStore.load()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
    // The phone app fetches /v1/credits with the Keychain-held API key and
    // stores the non-secret snapshot; the widget only renders that cache.
    let entry = UsageEntry(date: Date(), usage: VercelUsageStore.load())
    completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(15 * 60))))
  }
}

struct VercelWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "TokenPassUsage", provider: UsageProvider()) { entry in
      UsageWidgetView(entry: entry)
        .containerBackground(for: .widget) { OWColor.canvas }
    }
    .configurationDisplayName("Vercel Token Pass")
    .description("5-hour window and monthly Token Pass usage.")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
  }
}

struct UsageWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: UsageEntry

  private var usage: VercelUsage? { entry.usage }

  var body: some View {
    Group {
      switch family {
      case .accessoryInline:
        inline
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

  private var primaryFraction: Double? {
    usage?.window?.fractionUsed ?? usage?.passFraction
  }

  private static func percent(_ value: Double) -> String {
    "\(Int((value * 100).rounded()))%"
  }

  private static func money(_ value: Double) -> String {
    String(format: "$%.2f", value)
  }

  private static func resetText(_ date: Date?, now: Date) -> String {
    guard let date else { return "no reset time" }
    if date <= now { return "resets now" }
    let seconds = date.timeIntervalSince(now)
    if seconds >= 48 * 3600 { return "resets in \(Int((seconds / 86400).rounded(.up)))d" }
    if seconds >= 3600 { return "resets in \(Int((seconds / 3600).rounded(.up)))h" }
    return "resets in \(max(1, Int((seconds / 60).rounded(.up))))m"
  }

  // MARK: Home screen

  private var small: some View {
    VStack(alignment: .leading, spacing: OWSpace.sm) {
      header
      if let usage {
        Spacer(minLength: 0)
        if let window = usage.window {
          hero(window.fractionUsed)
          Text("of 5-hour window")
            .font(OWType.text(.footnote, .medium))
            .foregroundStyle(OWColor.textSecondary)
          bar(window.fractionUsed)
          Text("\(UsageWidgetView.money(window.usedUSD)) of \(UsageWidgetView.money(window.limitUSD)) · \(UsageWidgetView.resetText(window.resetsAt, now: entry.date))")
            .font(OWType.text(.caption))
            .foregroundStyle(OWColor.textSecondary)
            .lineLimit(2)
          Spacer(minLength: 0)
          monthlyLine(usage)
        } else if let fraction = usage.passFraction, let grant = usage.monthlyGrantUSD, let remaining = usage.passRemainingUSD {
          hero(fraction)
          Text("of monthly allowance")
            .font(OWType.text(.footnote, .medium))
            .foregroundStyle(OWColor.textSecondary)
          bar(fraction)
          Text("\(UsageWidgetView.money(remaining)) left of \(UsageWidgetView.money(grant)) · \(UsageWidgetView.resetText(usage.passResetsAt, now: entry.date))")
            .font(OWType.text(.caption))
            .foregroundStyle(OWColor.textSecondary)
            .lineLimit(2)
        } else {
          Text(usage.balanceUSD.map(UsageWidgetView.money) ?? "—")
            .font(OWType.rounded(.display, .bold))
            .foregroundStyle(OWColor.textPrimary)
          Text("AI Gateway credits")
            .font(OWType.text(.footnote, .medium))
            .foregroundStyle(OWColor.textSecondary)
        }
      } else {
        Spacer(minLength: 0)
        Text("Token Pass")
          .font(OWType.rounded(.title, .bold))
          .foregroundStyle(OWColor.textPrimary)
        Text("Add your Vercel AI Gateway key in OpenWatch to see usage here.")
          .font(OWType.text(.caption))
          .foregroundStyle(OWColor.textSecondary)
          .lineLimit(3)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  private var medium: some View {
    VStack(alignment: .leading, spacing: OWSpace.sm) {
      HStack {
        header
        Spacer()
        if let date = usage?.fetchedAt, date != .distantPast {
          Text("Updated \(date, style: .relative)")
            .font(OWType.text(.caption))
            .foregroundStyle(OWColor.textTertiary)
        }
      }
      if let usage {
        HStack(alignment: .top, spacing: OWSpace.lg) {
          gauge(
            title: usage.window == nil ? "MONTHLY ALLOWANCE" : "5-HOUR WINDOW",
            fraction: usage.window?.fractionUsed ?? usage.passFraction,
            detail: windowDetail(usage),
            footnote: usage.window == nil
              ? UsageWidgetView.resetText(usage.passResetsAt, now: entry.date)
              : "monthly \(UsageWidgetView.money(usage.passRemainingUSD ?? 0)) left"
          )
          gauge(
            title: "MONTHLY ALLOWANCE",
            fraction: usage.passFraction,
            detail: monthlyDetail(usage),
            footnote: usage.passResetsAt.map { UsageWidgetView.resetText($0, now: entry.date) } ?? "AI Gateway credits \(usage.balanceUSD.map(UsageWidgetView.money) ?? "—")"
          )
        }
        Spacer(minLength: 0)
      } else {
        Spacer(minLength: 0)
        Text("Add your Vercel AI Gateway key in OpenWatch to see Token Pass usage here.")
          .font(OWType.text(.footnote))
          .foregroundStyle(OWColor.textSecondary)
        Spacer(minLength: 0)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  private func hero(_ fraction: Double) -> some View {
    Text(UsageWidgetView.percent(fraction))
      .font(OWType.rounded(.display, .bold))
      .foregroundStyle(OWColor.meter(fraction))
  }

  private func gauge(title: String, fraction: Double?, detail: String, footnote: String) -> some View {
    VStack(alignment: .leading, spacing: OWSpace.xs) {
      Text(title)
        .font(OWType.label)
        .tracking(OWType.labelTracking)
        .foregroundStyle(OWColor.textTertiary)
        .lineLimit(1)
      Text(fraction.map(UsageWidgetView.percent) ?? "—")
        .font(OWType.rounded(.metric, .bold))
        .foregroundStyle(OWColor.meter(fraction ?? 0))
      bar(fraction ?? 0)
      Text(detail)
        .font(OWType.text(.caption, .medium))
        .foregroundStyle(OWColor.textPrimary)
        .lineLimit(1)
      Text(footnote)
        .font(OWType.text(.caption))
        .foregroundStyle(OWColor.textSecondary)
        .lineLimit(1)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func windowDetail(_ usage: VercelUsage) -> String {
    if let window = usage.window {
      return "\(UsageWidgetView.money(window.usedUSD)) of \(UsageWidgetView.money(window.limitUSD)) used"
    }
    if let used = usage.passUsedUSD, let grant = usage.monthlyGrantUSD {
      return "\(UsageWidgetView.money(used)) of \(UsageWidgetView.money(grant)) used"
    }
    return usage.hasPass ? "Token Pass active" : "No Token Pass"
  }

  private func monthlyDetail(_ usage: VercelUsage) -> String {
    guard let remaining = usage.passRemainingUSD, let grant = usage.monthlyGrantUSD else {
      return usage.balanceUSD.map { "Credits \(UsageWidgetView.money($0))" } ?? "—"
    }
    return "\(UsageWidgetView.money(remaining)) left of \(UsageWidgetView.money(grant))"
  }

  private func monthlyLine(_ usage: VercelUsage) -> some View {
    Text(monthlyDetail(usage))
      .font(OWType.text(.caption, .medium))
      .foregroundStyle(OWColor.textSecondary)
      .lineLimit(1)
  }

  private var header: some View {
    HStack(spacing: OWSpace.xs) {
      Image(systemName: "bolt.fill")
        .font(.system(size: 10, weight: .bold))
        .foregroundStyle(OWColor.accent)
      Text("TOKEN PASS")
        .font(OWType.label)
        .tracking(OWType.labelTracking)
        .foregroundStyle(OWColor.accent)
    }
  }

  private func bar(_ fraction: Double) -> some View {
    GeometryReader { proxy in
      ZStack(alignment: .leading) {
        Capsule().fill(OWColor.track)
        Capsule()
          .fill(OWColor.meter(fraction))
          .frame(width: max(OWSpace.xs, proxy.size.width * min(1, max(0, fraction))))
      }
    }
    .frame(height: OWSpace.sm)
  }

  // MARK: Lock screen

  private var inline: some View {
    if let fraction = primaryFraction {
      return Text("Token Pass \(UsageWidgetView.percent(fraction)) used")
    }
    return Text(usage == nil ? "Token Pass not connected" : "Token Pass")
  }

  private var circular: some View {
    ZStack {
      AccessoryWidgetBackground()
      if let fraction = primaryFraction {
        Gauge(value: min(1, max(0, fraction))) {
          Text("Token Pass")
        } currentValueLabel: {
          Text(UsageWidgetView.percent(fraction))
            .font(OWType.rounded(.footnote, .bold))
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(OWColor.accent)
      } else {
        Image(systemName: "bolt.fill").font(.system(size: 13, weight: .bold))
      }
    }
    .widgetAccentable()
    .accessibilityLabel(primaryFraction.map { "Token Pass \(UsageWidgetView.percent($0)) used" } ?? "Token Pass not connected")
  }

  private var rectangular: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: OWSpace.xs) {
        Image(systemName: "bolt.fill").font(.system(size: 9))
        Text("TOKEN PASS").font(OWType.label).tracking(OWType.labelTracking)
      }
      .foregroundStyle(OWColor.accent)
      .widgetAccentable()
      if let usage {
        if let window = usage.window {
          Text("5h \(UsageWidgetView.percent(window.fractionUsed)) · \(UsageWidgetView.resetText(window.resetsAt, now: entry.date))")
            .font(OWType.rounded(.footnote, .semibold))
            .lineLimit(1)
        }
        Text(usage.hasPass ? "monthly \(usage.passRemainingUSD.map(UsageWidgetView.money) ?? "—") left" : "credits \(usage.balanceUSD.map(UsageWidgetView.money) ?? "—")")
          .font(OWType.text(.caption))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      } else {
        Text("Not connected")
          .font(OWType.rounded(.footnote, .semibold))
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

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

/// Two concentric activity-style rings: outer = monthly allowance used,
/// inner = 5-hour window used. Token Pass Plus has no window, so only the
/// monthly ring is drawn.
struct TokenPassRings: View {
  var monthly: Double?
  var window: Double?
  var lineWidth: CGFloat = 8
  var gap: CGFloat = 3

  var body: some View {
    ZStack {
      if let monthly {
        ring(monthly, inset: 0, color: OWColor.meter(monthly))
      }
      if let window {
        ring(window, inset: lineWidth + gap, color: OWColor.meter(window).opacity(0.88))
      }
    }
    .accessibilityHidden(true)
  }

  private func ring(_ fraction: Double, inset: CGFloat, color: Color) -> some View {
    let clamped = min(1, max(0, fraction))
    return ZStack {
      Circle().stroke(OWColor.track, lineWidth: lineWidth)
      Circle()
        .trim(from: 0, to: max(clamped, 0.03))
        .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        .rotationEffect(.degrees(-90))
    }
    .padding(inset + lineWidth / 2)
  }
}

struct UsageWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: UsageEntry

  private var usage: VercelUsage? { entry.usage }
  private var monthlyFraction: Double? { usage?.passFraction }
  private var windowFraction: Double? { usage?.window?.fractionUsed }
  private var primaryFraction: Double? { windowFraction ?? monthlyFraction }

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
        HStack(alignment: .center, spacing: OWSpace.md) {
          TokenPassRings(monthly: monthlyFraction, window: windowFraction, lineWidth: 8, gap: 3)
            .frame(width: 92, height: 92)
            .overlay { ringCenter }
          VStack(alignment: .leading, spacing: OWSpace.sm) {
            if windowFraction != nil {
              legendRow("MONTHLY", monthlyFraction)
              legendRow("5-HOUR", windowFraction)
            } else if let monthly = monthlyFraction {
              legendRow("MONTHLY", monthly)
            } else if let balance = usage.balanceUSD {
              Text(UsageWidgetView.money(balance))
                .font(OWType.rounded(.title, .bold))
                .foregroundStyle(OWColor.textPrimary)
              Text("AI Gateway credits")
                .font(OWType.text(.caption))
                .foregroundStyle(OWColor.textSecondary)
                .lineLimit(2)
            }
            if let footnote = compactFootnote(usage) {
              Text(footnote)
                .font(OWType.text(.caption))
                .foregroundStyle(OWColor.textSecondary)
                .lineLimit(2)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        Spacer(minLength: 0)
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

  @ViewBuilder
  private var ringCenter: some View {
    if let window = windowFraction {
      VStack(spacing: 0) {
        Text(UsageWidgetView.percent(window))
          .font(OWType.rounded(.title, .bold))
          .foregroundStyle(OWColor.textPrimary)
          .minimumScaleFactor(0.7)
          .lineLimit(1)
        Text("5h")
          .font(OWType.text(.caption, .semibold))
          .foregroundStyle(OWColor.textSecondary)
      }
      .padding(OWSpace.lg)
    } else if let monthly = monthlyFraction {
      VStack(spacing: 0) {
        Text(UsageWidgetView.percent(monthly))
          .font(OWType.rounded(.title, .bold))
          .foregroundStyle(OWColor.textPrimary)
          .minimumScaleFactor(0.7)
          .lineLimit(1)
        Text("mo")
          .font(OWType.text(.caption, .semibold))
          .foregroundStyle(OWColor.textSecondary)
      }
      .padding(OWSpace.lg)
    } else {
      Image(systemName: "bolt.fill")
        .font(.system(size: 20, weight: .bold))
        .foregroundStyle(OWColor.accent)
    }
  }

  private func legendRow(_ label: String, _ fraction: Double?) -> some View {
    HStack(spacing: OWSpace.xs) {
      Circle()
        .fill(fraction.map(OWColor.meter) ?? OWColor.track)
        .frame(width: OWSpace.sm, height: OWSpace.sm)
      Text(label)
        .font(OWType.label)
        .tracking(OWType.labelTracking)
        .foregroundStyle(OWColor.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Spacer(minLength: 2)
      Text(fraction.map(UsageWidgetView.percent) ?? "—")
        .font(OWType.rounded(.footnote, .bold))
        .foregroundStyle(fraction.map(OWColor.meter) ?? OWColor.textSecondary)
        .lineLimit(1)
    }
  }

  private func compactFootnote(_ usage: VercelUsage) -> String? {
    if let window = usage.window {
      return "\(UsageWidgetView.money(window.usedUSD)) of \(UsageWidgetView.money(window.limitUSD)) · \(UsageWidgetView.resetText(window.resetsAt, now: entry.date))"
    }
    if let remaining = usage.passRemainingUSD {
      return "\(UsageWidgetView.money(remaining)) left · \(UsageWidgetView.resetText(usage.passResetsAt, now: entry.date))"
    }
    return nil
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
        HStack(alignment: .center, spacing: OWSpace.lg) {
          TokenPassRings(monthly: monthlyFraction, window: windowFraction, lineWidth: 10, gap: 4)
            .frame(width: 104, height: 104)
            .overlay { mediumRingCenter(usage) }
          VStack(alignment: .leading, spacing: OWSpace.sm) {
            if let window = usage.window {
              detailBlock(
                title: "5-HOUR WINDOW",
                fraction: window.fractionUsed,
                detail: "\(UsageWidgetView.money(window.usedUSD)) of \(UsageWidgetView.money(window.limitUSD)) used",
                footnote: UsageWidgetView.resetText(window.resetsAt, now: entry.date)
              )
            }
            if usage.hasPass {
              detailBlock(
                title: "MONTHLY ALLOWANCE",
                fraction: usage.passFraction,
                detail: monthlyDetail(usage),
                footnote: usage.passResetsAt.map { UsageWidgetView.resetText($0, now: entry.date) } ?? "monthly allowance"
              )
            } else if let balance = usage.balanceUSD {
              detailBlock(
                title: "AI GATEWAY CREDITS",
                fraction: nil,
                detail: UsageWidgetView.money(balance),
                footnote: "Token Pass is not active on this team"
              )
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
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

  @ViewBuilder
  private func mediumRingCenter(_ usage: VercelUsage) -> some View {
    if let window = windowFraction {
      VStack(spacing: 0) {
        Text(UsageWidgetView.percent(window))
          .font(OWType.rounded(.metric, .bold))
          .foregroundStyle(OWColor.textPrimary)
          .minimumScaleFactor(0.7)
          .lineLimit(1)
        Text("5-HOUR")
          .font(OWType.label)
          .tracking(OWType.labelTracking)
          .foregroundStyle(OWColor.textSecondary)
      }
      .padding(OWSpace.xl)
    } else if let monthly = monthlyFraction {
      VStack(spacing: 0) {
        Text(UsageWidgetView.percent(monthly))
          .font(OWType.rounded(.metric, .bold))
          .foregroundStyle(OWColor.textPrimary)
          .minimumScaleFactor(0.7)
          .lineLimit(1)
        Text("MONTHLY")
          .font(OWType.label)
          .tracking(OWType.labelTracking)
          .foregroundStyle(OWColor.textSecondary)
      }
      .padding(OWSpace.xl)
    } else {
      Image(systemName: "bolt.fill")
        .font(.system(size: 24, weight: .bold))
        .foregroundStyle(OWColor.accent)
    }
  }

  private func detailBlock(title: String, fraction: Double?, detail: String, footnote: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: OWSpace.xs) {
        Circle()
          .fill(fraction.map(OWColor.meter) ?? OWColor.textTertiary)
          .frame(width: OWSpace.sm, height: OWSpace.sm)
        Text(title)
          .font(OWType.label)
          .tracking(OWType.labelTracking)
          .foregroundStyle(OWColor.textTertiary)
          .lineLimit(1)
          .minimumScaleFactor(0.75)
      }
      HStack(alignment: .firstTextBaseline, spacing: OWSpace.xs) {
        if let fraction {
          Text(UsageWidgetView.percent(fraction))
            .font(OWType.rounded(.body, .bold))
            .foregroundStyle(OWColor.meter(fraction))
        }
        Text(detail)
          .font(OWType.text(.caption, .medium))
          .foregroundStyle(OWColor.textPrimary)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
      Text(footnote)
        .font(OWType.text(.caption))
        .foregroundStyle(OWColor.textSecondary)
        .lineLimit(1)
    }
  }

  private func monthlyDetail(_ usage: VercelUsage) -> String {
    guard let remaining = usage.passRemainingUSD, let grant = usage.monthlyGrantUSD else {
      return usage.balanceUSD.map { "Credits \(UsageWidgetView.money($0))" } ?? "—"
    }
    return "\(UsageWidgetView.money(remaining)) left of \(UsageWidgetView.money(grant))"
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

  // MARK: Lock screen

  private var inline: some View {
    if let window = windowFraction, let monthly = monthlyFraction {
      return Text("Token Pass 5h \(UsageWidgetView.percent(window)) · mo \(UsageWidgetView.percent(monthly))")
    }
    if let monthly = monthlyFraction {
      return Text("Token Pass \(UsageWidgetView.percent(monthly)) of monthly used")
    }
    return Text(usage == nil ? "Token Pass not connected" : "Token Pass")
  }

  private var circular: some View {
    ZStack {
      AccessoryWidgetBackground()
      if let window = windowFraction {
        concentricRings(monthly: monthlyFraction, window: window)
      } else if let fraction = primaryFraction {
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
    .accessibilityLabel(circularAccessibilityLabel)
  }

  /// Lock Screen version of the two rings: outer monthly, inner 5-hour.
  private func concentricRings(monthly: Double?, window: Double) -> some View {
    ZStack {
      if let monthly {
        Circle()
          .stroke(Color.primary.opacity(0.18), lineWidth: 3.5)
          .padding(4)
        Circle()
          .trim(from: 0, to: max(0.03, min(1, monthly)))
          .stroke(Color.primary, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
          .rotationEffect(.degrees(-90))
          .padding(4)
      }
      Circle()
        .stroke(Color.primary.opacity(0.14), lineWidth: 3)
        .padding(monthly == nil ? 4 : 11)
      Circle()
        .trim(from: 0, to: max(0.03, min(1, window)))
        .stroke(Color.primary.opacity(0.65), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        .rotationEffect(.degrees(-90))
        .padding(monthly == nil ? 4 : 11)
      Text(UsageWidgetView.percent(window))
        .font(OWType.rounded(.caption, .bold))
        .minimumScaleFactor(0.7)
        .lineLimit(1)
        .padding(OWSpace.md)
    }
  }

  private var circularAccessibilityLabel: String {
    if let window = windowFraction, let monthly = monthlyFraction {
      return "Token Pass: 5-hour window \(UsageWidgetView.percent(window)) used, monthly \(UsageWidgetView.percent(monthly)) used"
    }
    if let fraction = primaryFraction {
      return "Token Pass \(UsageWidgetView.percent(fraction)) used"
    }
    return "Token Pass not connected"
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
        if let monthly = usage.passFraction {
          Text("mo \(UsageWidgetView.percent(monthly)) · \(usage.passRemainingUSD.map(UsageWidgetView.money) ?? "—") left")
            .font(OWType.text(.caption))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        } else {
          Text("credits \(usage.balanceUSD.map(UsageWidgetView.money) ?? "—")")
            .font(OWType.text(.caption))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      } else {
        Text("Not connected")
          .font(OWType.rounded(.footnote, .semibold))
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

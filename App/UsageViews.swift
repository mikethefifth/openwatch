import SwiftUI

struct LiveActivityCard: View {
  @Bindable var model: PhoneModel

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("LIVE ACTIVITY").font(OCPhone.mono(11)).tracking(1.4).foregroundStyle(OCPhone.dim)
      Toggle("Track active sessions", isOn: Binding(
        get: { model.liveActivityEnabled },
        set: { model.setLiveActivity($0) }
      ))
      .font(OCPhone.body(14, weight: .medium))
      .tint(OCPhone.accent)
      Text("Working and waiting sessions stay on the Lock Screen and in the Dynamic Island while something is running. Add the OpenWatch widgets from the Home Screen or Lock Screen editor.")
        .font(OCPhone.body(13))
        .foregroundStyle(OCPhone.weak)
        .fixedSize(horizontal: false, vertical: true)
    }
    .phoneCard()
  }
}

struct VercelUsageCard: View {
  @Bindable var model: PhoneModel

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 6) {
        Image(systemName: "bolt.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(OCPhone.accent)
        Text("VERCEL TOKEN PASS").font(OCPhone.mono(11)).tracking(1.4).foregroundStyle(OCPhone.dim)
        Spacer()
        if model.hasUsageKey || model.usage != nil {
          Button("Disconnect", role: .destructive) { model.clearUsageKey() }
            .font(OCPhone.body(12, weight: .medium))
            .foregroundStyle(OCPhone.danger)
        }
      }

      if model.hasUsageKey || model.usage != nil {
        connectedBody
      } else {
        keyForm
      }
    }
    .phoneCard()
  }

  private var keyForm: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Paste a Vercel AI Gateway API key to see your Token Pass 5-hour window and monthly allowance here, on your widgets and on the Lock Screen. The key is stored in the Keychain.")
        .font(OCPhone.body(13))
        .foregroundStyle(OCPhone.weak)
        .fixedSize(horizontal: false, vertical: true)
      SecureField("AI Gateway API key", text: $model.usageKeyDraft)
        .font(OCPhone.mono(13, weight: .regular))
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
      Button {
        Task { await model.saveUsageKey() }
      } label: {
        HStack(spacing: 7) {
          if model.usageBusy { ProgressView().controlSize(.small) }
          Text(model.usageBusy ? "Checking…" : "Connect")
        }
        .font(OCPhone.body(14, weight: .semibold))
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .tint(OCPhone.accent)
      .foregroundStyle(.black)
      .disabled(model.usageBusy || model.usageKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      if let error = model.usageError {
        Text(error).font(OCPhone.body(12)).foregroundStyle(OCPhone.danger)
      }
    }
  }

  @ViewBuilder
  private var connectedBody: some View {
    if let usage = model.usage {
      if let window = usage.window {
        meter(
          title: "5-HOUR WINDOW",
          fraction: window.fractionUsed,
          percentText: percent(window.fractionUsed),
          detail: "\(money(window.usedUSD)) of \(money(window.limitUSD)) used",
          footnote: resetsText(window.resetsAt)
        )
      }
      if let fraction = usage.passFraction, let grant = usage.monthlyGrantUSD, let remaining = usage.passRemainingUSD {
        meter(
          title: "MONTHLY ALLOWANCE",
          fraction: fraction,
          percentText: percent(fraction),
          detail: "\(money(remaining)) left of \(money(grant))",
          footnote: resetsText(usage.passResetsAt)
        )
      } else if let remaining = usage.passRemainingUSD {
        Text("Token Pass: \(money(remaining)) remaining")
          .font(OCPhone.body(14, weight: .semibold))
          .foregroundStyle(OCPhone.text)
      }
      if !usage.hasPass, let balance = usage.balanceUSD {
        Text("AI Gateway credits: \(money(balance))")
          .font(OCPhone.body(14, weight: .semibold))
          .foregroundStyle(OCPhone.text)
      }
      if usage.fetchedAt != .distantPast {
        Text("Updated \(usage.fetchedAt.formatted(date: .omitted, time: .shortened))")
          .font(OCPhone.mono(10, weight: .regular))
          .foregroundStyle(OCPhone.dim)
      }
    } else if model.usageBusy {
      HStack(spacing: 8) {
        ProgressView().controlSize(.small)
        Text("Fetching usage…").font(OCPhone.body(13)).foregroundStyle(OCPhone.weak)
      }
    } else {
      Text("Connected. Tap Refresh usage to fetch Token Pass usage.")
        .font(OCPhone.body(13))
        .foregroundStyle(OCPhone.weak)
        .fixedSize(horizontal: false, vertical: true)
    }

    if let error = model.usageError {
      Text(error)
        .font(OCPhone.body(12))
        .foregroundStyle(OCPhone.danger)
        .fixedSize(horizontal: false, vertical: true)
    }

    if model.hasUsageKey {
      Button {
        Task { await model.refreshUsage() }
      } label: {
        HStack(spacing: 7) {
          if model.usageBusy { ProgressView().controlSize(.small) }
          Text("Refresh usage")
        }
        .font(OCPhone.body(13, weight: .medium))
      }
      .buttonStyle(.bordered)
      .tint(OCPhone.accent)
      .disabled(model.usageBusy)
    }
  }

  private func meter(title: String, fraction: Double, percentText: String, detail: String, footnote: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(alignment: .firstTextBaseline) {
        Text(title).font(OCPhone.mono(10)).tracking(1.2).foregroundStyle(OCPhone.weak)
        Spacer()
        Text(percentText)
          .font(OCPhone.body(18, weight: .bold))
          .foregroundStyle(meterColor(fraction))
      }
      GeometryReader { proxy in
        ZStack(alignment: .leading) {
          Capsule().fill(Color.white.opacity(0.1))
          Capsule().fill(meterColor(fraction)).frame(width: max(4, proxy.size.width * min(1, max(0, fraction))))
        }
      }
      .frame(height: 6)
      HStack {
        Text(detail).font(OCPhone.body(12, weight: .medium)).foregroundStyle(OCPhone.text)
        Spacer()
        Text(footnote).font(OCPhone.body(11)).foregroundStyle(OCPhone.dim)
      }
    }
  }

  private func meterColor(_ fraction: Double) -> Color {
    if fraction >= 0.9 { return OCPhone.danger }
    if fraction >= 0.7 { return Color(red: 0.96, green: 0.77, blue: 0.26) }
    return OCPhone.ok
  }

  private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

  private func money(_ value: Double) -> String { String(format: "$%.2f", value) }

  private func resetsText(_ date: Date?) -> String {
    guard let date else { return "" }
    if date <= Date() { return "resets now" }
    let seconds = date.timeIntervalSinceNow
    if seconds >= 48 * 3600 { return "resets in \(Int((seconds / 86400).rounded(.up)))d" }
    if seconds >= 3600 { return "resets in \(Int((seconds / 3600).rounded(.up)))h" }
    return "resets in \(max(1, Int((seconds / 60).rounded(.up))))m"
  }
}

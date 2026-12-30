import SwiftUI

struct LiveActivityCard: View {
  @Bindable var model: PhoneModel

  var body: some View {
    VStack(alignment: .leading, spacing: OWSpace.md) {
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
    VStack(alignment: .leading, spacing: OWSpace.md) {
      HStack(spacing: OWSpace.sm) {
        Image(systemName: "bolt.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(OCPhone.accent)
        Text("VERCEL TOKEN PASS").font(OCPhone.mono(11)).tracking(1.4).foregroundStyle(OCPhone.dim)
        Spacer()
        if model.hasUsageKey || model.usage != nil {
          Button(model.usageIsOAuth ? "Sign out" : "Disconnect", role: .destructive) { model.clearUsageKey() }
            .font(OCPhone.body(12, weight: .medium))
            .foregroundStyle(OCPhone.danger)
        }
      }

      if model.hasUsageKey || model.usage != nil {
        connectedBody
      } else if !model.oauthTeams.isEmpty {
        teamPicker
      } else {
        connectForm
      }
    }
    .phoneCard()
  }

  private var connectForm: some View {
    VStack(alignment: .leading, spacing: OWSpace.md) {
      Text("Sign in with your Vercel account to see Token Pass usage here, on your widgets and on the Lock Screen. Tokens stay in the Keychain; no password ever reaches the app.")
        .font(OCPhone.body(13))
        .foregroundStyle(OCPhone.weak)
        .fixedSize(horizontal: false, vertical: true)

      Button {
        Task { await model.signInWithVercel() }
      } label: {
        HStack(spacing: OWSpace.sm) {
          if model.signInBusy {
            ProgressView().controlSize(.small)
          } else {
            Image(systemName: "bolt.fill")
          }
          Text(model.signInBusy ? "Waiting for Vercel…" : "Sign in with Vercel")
        }
        .font(OCPhone.body(15, weight: .semibold))
        .frame(maxWidth: .infinity)
        .padding(.vertical, OWSpace.xs)
      }
      .buttonStyle(.borderedProminent)
      .tint(OCPhone.accent)
      .foregroundStyle(.black)
      .disabled(model.signInBusy)

      HStack(spacing: OWSpace.sm) {
        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
        Text("OR USE AN API KEY").font(OCPhone.mono(10)).tracking(1.2).foregroundStyle(OCPhone.dim).fixedSize()
        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
      }

      SecureField("AI Gateway API key", text: $model.usageKeyDraft)
        .font(OCPhone.mono(13, weight: .regular))
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(OWSpace.md)
        .background(RoundedRectangle(cornerRadius: OWRadius.md, style: .continuous).fill(Color.black.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: OWRadius.md, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))

      Button {
        Task { await model.saveUsageKey() }
      } label: {
        HStack(spacing: OWSpace.sm) {
          if model.usageBusy { ProgressView().controlSize(.small) }
          Text("Use API key")
        }
        .font(OCPhone.body(13, weight: .medium))
      }
      .buttonStyle(.bordered)
      .tint(OCPhone.accent)
      .disabled(model.usageBusy || model.signInBusy || model.usageKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

      if let error = model.usageError {
        Text(error)
          .font(OCPhone.body(12))
          .foregroundStyle(OCPhone.danger)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private var teamPicker: some View {
    VStack(alignment: .leading, spacing: OWSpace.sm) {
      Text("CHOOSE A TEAM").font(OCPhone.mono(11)).tracking(1.4).foregroundStyle(OCPhone.weak)
      Text("Token Pass is shared across a team. Pick the one to show.")
        .font(OCPhone.body(13))
        .foregroundStyle(OCPhone.weak)
        .fixedSize(horizontal: false, vertical: true)
      ForEach(model.oauthTeams) { team in
        Button {
          Task { await model.chooseTeam(team) }
        } label: {
          HStack(spacing: OWSpace.sm) {
            VStack(alignment: .leading, spacing: 0) {
              Text(team.displayName).font(OCPhone.body(15, weight: .semibold)).foregroundStyle(OCPhone.text)
              if let slug = team.slug {
                Text(slug).font(OCPhone.mono(11, weight: .regular)).foregroundStyle(OCPhone.dim)
              }
            }
            Spacer()
            if model.signInBusy {
              ProgressView().controlSize(.small)
            } else {
              Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(OCPhone.dim)
            }
          }
          .padding(OWSpace.md)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(RoundedRectangle(cornerRadius: OWRadius.md, style: .continuous).fill(Color.white.opacity(0.05)))
        }
        .buttonStyle(.plain)
        .disabled(model.signInBusy)
      }
      if let error = model.usageError {
        Text(error)
          .font(OCPhone.body(12))
          .foregroundStyle(OCPhone.danger)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  @ViewBuilder
  private var connectedBody: some View {
    if let account = model.usageAccount {
      HStack(spacing: OWSpace.xs) {
        Image(systemName: model.usageIsOAuth ? "person.badge.key.fill" : "key.fill")
          .font(.system(size: 10, weight: .semibold))
          .foregroundStyle(OCPhone.accent)
        Text(account)
          .font(OCPhone.body(12, weight: .medium))
          .foregroundStyle(OCPhone.weak)
          .lineLimit(1)
      }
    }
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
          .font(OCPhone.body(15, weight: .semibold))
          .foregroundStyle(OCPhone.text)
      }
      if !usage.hasPass, let balance = usage.balanceUSD {
        Text("AI Gateway credits: \(money(balance))")
          .font(OCPhone.body(15, weight: .semibold))
          .foregroundStyle(OCPhone.text)
      }
      if usage.fetchedAt != .distantPast {
        Text("Updated \(usage.fetchedAt.formatted(date: .omitted, time: .shortened))")
          .font(OCPhone.mono(11, weight: .regular))
          .foregroundStyle(OCPhone.dim)
      }
    } else if model.usageBusy {
      HStack(spacing: OWSpace.sm) {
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
        HStack(spacing: OWSpace.sm) {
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
    VStack(alignment: .leading, spacing: OWSpace.xs) {
      HStack(alignment: .firstTextBaseline) {
        Text(title).font(OCPhone.mono(11)).tracking(1.4).foregroundStyle(OCPhone.weak)
        Spacer()
        Text(percentText)
          .font(OCPhone.body(20, weight: .bold))
          .foregroundStyle(OWColor.meter(fraction))
      }
      GeometryReader { proxy in
        ZStack(alignment: .leading) {
          Capsule().fill(OWColor.track)
          Capsule().fill(OWColor.meter(fraction)).frame(width: max(OWSpace.xs, proxy.size.width * min(1, max(0, fraction))))
        }
      }
      .frame(height: OWSpace.sm)
      HStack {
        Text(detail).font(OCPhone.body(12, weight: .medium)).foregroundStyle(OCPhone.text)
        Spacer()
        Text(footnote).font(OCPhone.body(12)).foregroundStyle(OCPhone.dim)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(title): \(percentText). \(detail). \(footnote)")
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

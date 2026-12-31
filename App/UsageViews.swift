import SwiftUI

/// Native settings page for Vercel Token Pass: connect or sign in, then read
/// usage in two clean meter rows with refresh and disconnect actions.
struct TokenPassDetailView: View {
  @Bindable var model: PhoneModel

  var body: some View {
    List {
      if model.hasUsageKey || model.usage != nil {
        connectedSections
      } else if !model.oauthTeams.isEmpty {
        teamSections
      } else {
        connectSections
      }
    }
    .listStyle(.insetGrouped)
    .navigationTitle("Token Pass")
    .navigationBarTitleDisplayMode(.inline)
  }

  // MARK: Connected

  @ViewBuilder
  private var connectedSections: some View {
    if let account = model.usageAccount {
      Section {
        LabeledContent("Account", value: account)
      }
    }

    if let usage = model.usage {
      Section {
        if let window = usage.window {
          UsageMeterRow(
            title: "5-Hour Window",
            fraction: window.fractionUsed,
            detail: "\(money(window.usedUSD)) of \(money(window.limitUSD)) used",
            footnote: resetsText(window.resetsAt)
          )
        }
        if let fraction = usage.passFraction,
           let grant = usage.monthlyGrantUSD,
           let remaining = usage.passRemainingUSD {
          UsageMeterRow(
            title: "Monthly Allowance",
            fraction: fraction,
            detail: "\(money(remaining)) left of \(money(grant))",
            footnote: resetsText(usage.passResetsAt)
          )
        } else if let remaining = usage.passRemainingUSD {
          LabeledContent("Monthly Allowance", value: "\(money(remaining)) remaining")
        }
        if !usage.hasPass, let balance = usage.balanceUSD {
          LabeledContent("AI Gateway Credits", value: money(balance))
        }
        if model.hasUsageKey {
          Button {
            Task { await model.refreshUsage() }
          } label: {
            HStack(spacing: 8) {
              if model.usageBusy { ProgressView().controlSize(.small) }
              Text("Refresh Usage")
            }
          }
          .disabled(model.usageBusy)
        }
      } header: {
        Text("Usage")
      } footer: {
        if usage.fetchedAt != .distantPast {
          Text("Updated \(usage.fetchedAt.formatted(date: .omitted, time: .shortened))")
        }
      }
    } else if model.usageBusy {
      Section {
        HStack(spacing: 10) {
          ProgressView().controlSize(.small)
          Text("Fetching usage…").foregroundStyle(.secondary)
        }
      }
    } else {
      Section {
        Text("Usage hasn’t been fetched yet.")
          .foregroundStyle(.secondary)
        if model.hasUsageKey {
          Button {
            Task { await model.refreshUsage() }
          } label: {
            Text("Refresh Usage")
          }
          .disabled(model.usageBusy)
        }
      }
    }

    if let error = model.usageError {
      Section {
        Text(error)
          .font(.footnote)
          .foregroundStyle(OCPhone.danger)
          .fixedSize(horizontal: false, vertical: true)
      }
    }

    Section {
      Button(role: .destructive) {
        model.clearUsageKey()
      } label: {
        Text(model.usageIsOAuth ? "Sign Out" : "Disconnect")
      }
    }
  }

  // MARK: Team picker

  private var teamSections: some View {
    Section {
      ForEach(model.oauthTeams) { team in
        Button {
          Task { await model.chooseTeam(team) }
        } label: {
          HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
              Text(team.displayName)
                .foregroundStyle(.primary)
              if let slug = team.slug {
                Text(slug)
                  .font(.footnote)
                  .foregroundStyle(.secondary)
              }
            }
            Spacer()
            if model.signInBusy {
              ProgressView().controlSize(.small)
            } else {
              Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
            }
          }
          .contentShape(Rectangle())
        }
        .disabled(model.signInBusy)
      }
      if let error = model.usageError {
        Text(error)
          .font(.footnote)
          .foregroundStyle(OCPhone.danger)
      }
    } header: {
      Text("Choose Team")
    } footer: {
      Text("Token Pass is shared across a team. Pick the one to show.")
    }
  }

  // MARK: Connect

  @ViewBuilder
  private var connectSections: some View {
    Section {
      Button {
        Task { await model.signInWithVercel() }
      } label: {
        HStack(spacing: 8) {
          if model.signInBusy {
            ProgressView().controlSize(.small)
          } else {
            Image(systemName: "bolt.fill")
          }
          Text(model.signInBusy ? "Waiting for Vercel…" : "Sign in with Vercel")
        }
      }
      .disabled(model.signInBusy)
    } header: {
      Text("Account")
    } footer: {
      Text("See Token Pass usage here, on your widgets and on the Lock Screen.")
    }

    Section {
      SecureField("AI Gateway API Key", text: $model.usageKeyDraft)
        .font(.body.monospaced())
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .frame(minHeight: 40)
      Button {
        Task { await model.saveUsageKey() }
      } label: {
        HStack(spacing: 8) {
          if model.usageBusy { ProgressView().controlSize(.small) }
          Text("Use API Key")
        }
      }
      .disabled(
        model.usageBusy
          || model.signInBusy
          || model.usageKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      )
    } header: {
      Text("API Key")
    } footer: {
      Text("Or use an AI Gateway API key. It stays in the Keychain.")
    }

    if let error = model.usageError {
      Section {
        Text(error)
          .font(.footnote)
          .foregroundStyle(OCPhone.danger)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  // MARK: Formatting

  private func percent(_ value: Double) -> String {
    "\(Int((value * 100).rounded()))%"
  }

  private func money(_ value: Double) -> String {
    String(format: "$%.2f", value)
  }

  private func resetsText(_ date: Date?) -> String {
    guard let date else { return "" }
    if date <= Date() { return "resets now" }
    let seconds = date.timeIntervalSinceNow
    if seconds >= 48 * 3600 { return "resets in \(Int((seconds / 86400).rounded(.up)))d" }
    if seconds >= 3600 { return "resets in \(Int((seconds / 3600).rounded(.up)))h" }
    return "resets in \(max(1, Int((seconds / 60).rounded(.up))))m"
  }
}

private struct UsageMeterRow: View {
  let title: String
  let fraction: Double
  let detail: String
  let footnote: String

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline) {
        Text(title)
          .font(.body)
          .foregroundStyle(.primary)
        Spacer()
        Text("\(Int((fraction * 100).rounded()))%")
          .font(.title3.weight(.semibold))
          .monospacedDigit()
          .foregroundStyle(OWColor.meter(fraction))
      }
      GeometryReader { proxy in
        ZStack(alignment: .leading) {
          Capsule().fill(OWColor.track)
          Capsule()
            .fill(OWColor.meter(fraction))
            .frame(width: max(4, proxy.size.width * min(1, max(0, fraction))))
        }
      }
      .frame(height: 8)
      HStack(spacing: 8) {
        Text(detail)
          .font(.footnote)
          .foregroundStyle(.secondary)
        Spacer(minLength: 4)
        Text(footnote)
          .font(.footnote)
          .foregroundStyle(.tertiary)
      }
    }
    .padding(.vertical, 6)
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(title): \(Int((fraction * 100).rounded()))%. \(detail). \(footnote)")
  }
}

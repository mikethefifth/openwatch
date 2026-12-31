import SwiftUI

@MainActor
private enum SessionCategory {
  case needsYou
  case working
  case recent

  var title: String {
    switch self {
    case .needsYou: "Needs you"
    case .working: "Working"
    case .recent: "Recent"
    }
  }

  var color: Color {
    switch self {
    case .needsYou: OC.accent
    case .working: OC.ok
    case .recent: OC.weak
    }
  }
}

/// Home is a vertically paged card stack: an overview card first, then one card
/// per session in priority order. The Digital Crown or a swipe moves between
/// cards, like the Activity and Weather apps on watchOS.
struct HomeView: View {
  @Bindable var model: WatchModel
  var onOpen: (SessionSnapshot) -> Void = { _ in }
  @State private var showServer = false
  @State private var showNew = false
  @State private var selectedPage: HomePage = .overview

  private enum HomePage: Hashable {
    case overview
    case session(String)
  }

  private struct SessionPage: Identifiable {
    let snapshot: SessionSnapshot
    let category: SessionCategory
    var id: String { snapshot.id }
  }

  private var pages: [SessionPage] {
    var result: [SessionPage] = []
    result += model.needsYou.map { SessionPage(snapshot: $0, category: .needsYou) }
    result += model.working.map { SessionPage(snapshot: $0, category: .working) }
    result += model.recent.map { SessionPage(snapshot: $0, category: .recent) }
    return result
  }

  var body: some View {
    TabView(selection: $selectedPage) {
      overviewPage
        .tag(HomePage.overview)

      ForEach(pages) { page in
        NavigationLink(value: page.snapshot) {
          SessionCardPage(snapshot: page.snapshot, category: page.category)
        }
        .buttonStyle(.plain)
        .tag(HomePage.session(page.id))
        .contextMenu {
          Button(role: .destructive) {
            Task { await model.remove(page.snapshot.session) }
          } label: {
            Label("Delete session", systemImage: "trash")
          }
        }
      }
    }
    .tabViewStyle(.verticalPage)
    .background(OC.canvas)
    .onChange(of: pages.map(\.id)) { _, ids in
      if case let .session(id) = selectedPage, !ids.contains(id) {
        selectedPage = .overview
      }
    }
    .onAppear {
      #if DEBUG
      if Demo.screen == "new" { showNew = true }
      #endif
    }
    .navigationTitle("")
    .navigationBarTitleDisplayMode(.inline)
    .sheet(isPresented: $showServer) {
      ServerSheet(model: model)
        .buttonBorderShape(.roundedRectangle(radius: OC.corner))
    }
    .sheet(isPresented: $showNew) {
      NewSessionView(model: model) { snapshot in
        showNew = false
        onOpen(snapshot)
      }
      .buttonBorderShape(.roundedRectangle(radius: OC.corner))
    }
  }

  // MARK: Overview card

  private var overviewPage: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 8) {
        Button { showServer = true } label: { header }
          .buttonStyle(.plain)

        Button {
          Task { await model.refresh(force: true) }
        } label: {
          ZStack {
            Circle().fill(OC.surfaceHigh)
            if model.isRefreshing {
              ProgressView().controlSize(.mini).tint(OC.accent)
            } else {
              Image(systemName: "arrow.clockwise")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(OC.accent)
            }
          }
          .frame(width: 32, height: 32)
        }
        .buttonStyle(.plain)
        .disabled(model.isRefreshing)
      }

      if !model.snapshots.isEmpty {
        HStack(alignment: .top, spacing: 8) {
          summaryTile(model.needsYou.count, "Needs", color: model.needsYou.isEmpty ? OC.dim : OC.accent)
          summaryTile(model.working.count, "Working", color: model.working.isEmpty ? OC.dim : OC.ok)
          summaryTile(model.recent.count, "Recent", color: model.recent.isEmpty ? OC.dim : OC.weak)
        }
      }

      if model.phase == .offline {
        if model.snapshots.isEmpty {
          offlineCard
        } else {
          cachedCard
        }
      }

      if model.snapshots.isEmpty && model.phase == .ready {
        emptyCard
      } else if model.snapshots.isEmpty && model.phase == .loading {
        loadingCard
      }

      Spacer(minLength: 0)

      Button { showNew = true } label: {
        HStack(spacing: 5) {
          Image(systemName: "plus").font(.system(size: 10, weight: .bold))
          Text("New session").font(OC.meta(11))
        }
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(OCOutlineButtonStyle(tint: OC.accent))
    }
    .padding(16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(pageBackground)
    .padding(.horizontal, 4)
    .padding(.vertical, 2)
  }

  private var pageBackground: some View {
    RoundedRectangle(cornerRadius: 22, style: .continuous)
      .fill(OC.surface)
      .overlay(
        RoundedRectangle(cornerRadius: 22, style: .continuous)
          .strokeBorder(OC.border, lineWidth: 1)
      )
  }

  private func summaryTile(_ value: Int, _ label: String, color: Color) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text("\(value)")
        .font(.system(size: 22, weight: .bold, design: .rounded))
        .foregroundStyle(color)
      Text(label.uppercased())
        .font(OC.meta(8))
        .tracking(0.6)
        .foregroundStyle(color)
        .lineLimit(1)
        .minimumScaleFactor(0.65)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 8)
    .padding(.vertical, 8)
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(OC.surfaceHigh)
    )
  }

  private var header: some View {
    HStack(spacing: 9) {
      OpenWatchMark()
        .frame(width: 36, height: 36)

      VStack(alignment: .leading, spacing: 1) {
        Text(model.serverName)
          .font(OC.title(14))
          .foregroundStyle(OC.text)
          .lineLimit(1)
        Text(statusLine)
          .font(OC.meta(10))
          .foregroundStyle(model.phase == .offline ? OC.danger : OC.weak)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
      Spacer(minLength: 0)
      if model.phase == .loading {
        ProgressView().controlSize(.mini).tint(OC.accent)
      } else if model.phase == .offline {
        Image(systemName: "wifi.slash").font(.system(size: 11)).foregroundStyle(OC.danger)
      }
    }
  }

  private var statusLine: String {
    switch model.phase {
    case .idle:
      return "not connected"
    case .loading:
      if let last = model.lastUpdated, !model.snapshots.isEmpty {
        let age = RelativeTime.short(last)
        return age == "now" ? "connecting · cached" : "connecting · \(age) ago"
      }
      return "connecting…"
    case .offline:
      if let last = model.lastUpdated, !model.snapshots.isEmpty {
        let age = RelativeTime.short(last)
        return age == "now" ? "offline · cached" : "offline · \(age) ago"
      }
      return model.errorText ?? "offline"
    case .ready:
      guard let updated = model.lastUpdated else { return "online" }
      return "online · \(RelativeTime.short(updated))"
    }
  }

  private var offlineCard: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Image(systemName: "wifi.exclamationmark").font(.system(size: 12))
        Text(model.snapshots.isEmpty ? "Can’t reach the server" : "Showing last known state")
          .font(OC.title(12))
      }
      .foregroundStyle(OC.danger)
      Text(offlineMessage)
        .font(OC.body(11))
        .foregroundStyle(OC.weak)
        .fixedSize(horizontal: false, vertical: true)
      Button("Try again") { Task { await model.refresh(force: true) } }
        .font(OC.meta(11))
        .buttonStyle(OCOutlineButtonStyle(tint: OC.accent))
        .padding(.top, 2)
    }
  }

  private var offlineMessage: String {
    if !model.snapshots.isEmpty, let last = model.lastUpdated {
      let age = RelativeTime.short(last)
      return age == "now"
        ? "From just now. The Watch keeps this until the server answers again."
        : "From \(age) ago. The Watch keeps this until the server answers again."
    }
    return model.errorText ?? "Check that your Mac is awake and on the same network."
  }

  private var cachedCard: some View {
    HStack(spacing: 5) {
      Image(systemName: "wifi.slash").font(.system(size: 10))
      Text("Offline · last known \(RelativeTime.short(model.lastUpdated ?? Date()))")
        .font(OC.meta(10))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
      Spacer(minLength: 0)
    }
    .foregroundStyle(OC.danger)
  }

  private var loadingCard: some View {
    HStack(spacing: 7) {
      ProgressView().controlSize(.mini).tint(OC.accent)
      Text("Connecting to \(model.serverName)…")
        .font(OC.body(11))
        .foregroundStyle(OC.weak)
    }
  }

  private var emptyCard: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text("No sessions yet").font(OC.title(12)).foregroundStyle(OC.text)
      Text("Start one in OpenCode on your Mac, or send a prompt from the iPhone app.")
        .font(OC.body(11))
        .foregroundStyle(OC.weak)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// One full-screen session card in the vertical stack.
private struct SessionCardPage: View {
  let snapshot: SessionSnapshot
  let category: SessionCategory

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 6) {
        StatusDot(state: snapshot.state, size: 7)
        Text(category.title.uppercased())
          .font(OC.meta(10))
          .tracking(1.2)
          .foregroundStyle(category.color)
        Spacer(minLength: 0)
        Text(RelativeTime.short(snapshot.session.lastActivity))
          .font(OC.meta(9))
          .foregroundStyle(OC.dim)
      }

      Text(snapshot.title)
        .font(OC.title(20))
        .foregroundStyle(OC.text)
        .lineLimit(4)
        .minimumScaleFactor(0.85)
        .multilineTextAlignment(.leading)

      if snapshot.needsYou {
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 5) {
            Image(systemName: "hand.raised.fill").font(.system(size: 11))
            Text(requestLine)
              .lineLimit(4)
              .fixedSize(horizontal: false, vertical: true)
          }
          .font(OC.body(14))
          .foregroundStyle(OC.accent)
        }
      } else if let preview = snapshot.preview, !preview.isEmpty {
        Text(preview)
          .font(OC.body(14))
          .foregroundStyle(OC.text.opacity(0.85))
          .lineSpacing(2)
          .lineLimit(7)
          .multilineTextAlignment(.leading)
      } else {
        Text(snapshot.state == .working ? "Working…" : "No messages yet")
          .font(OC.body(14))
          .foregroundStyle(OC.weak)
      }

      Spacer(minLength: 0)

      HStack(spacing: 4) {
        Text("Open").font(OC.meta(11))
        Spacer(minLength: 0)
        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
      }
      .foregroundStyle(category.color)
    }
    .padding(16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(
      RoundedRectangle(cornerRadius: 22, style: .continuous)
        .fill(OC.surface)
        .overlay(
          RoundedRectangle(cornerRadius: 22, style: .continuous)
            .strokeBorder(OC.border, lineWidth: 1)
        )
    )
    .padding(.horizontal, 4)
    .padding(.vertical, 2)
    .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    .accessibilityElement(children: .combine)
  }

  private var requestLine: String {
    if let permission = snapshot.permissions.first { return permission.summary }
    if let form = snapshot.forms.first { return form.title }
    return "Needs your input"
  }
}

struct ServerSheet: View {
  @Bindable var model: WatchModel
  @Environment(\.dismiss) private var dismiss
  @State private var confirmUnpair = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        Text(model.serverName).font(OC.title(15))
        if let config = model.config {
          Text(config.displayAddress).font(OC.meta(10)).foregroundStyle(OC.weak)
          if let version = model.info?.version {
            Text("OpenCode \(version)").font(OC.meta(10)).foregroundStyle(OC.dim)
          }
          Text("App \(AppBuild.display)").font(OC.meta(10)).foregroundStyle(OC.dim)
        }
        VStack(alignment: .leading, spacing: 5) {
          Text("REFRESH").font(OC.meta(9)).tracking(1.2).foregroundStyle(OC.dim)
          HStack(spacing: 6) {
            ForEach(RefreshCadence.allCases) { cadence in
              Button(cadence.label) { model.setCadence(cadence) }
                .buttonStyle(OCOutlineButtonStyle(
                  tint: model.cadence == cadence ? OC.accent : OC.text.opacity(0.45),
                  verticalPadding: 5
                ))
            }
          }
          Text("While a run is active")
            .font(OC.meta(9))
            .foregroundStyle(OC.dim)
          if let stat = model.lastRefreshStat {
            Text(stat.viaPhone ? "Last: via iPhone" : "Last: \(stat.requests) req · \(stat.milliseconds) ms")
              .font(OC.meta(9))
              .foregroundStyle(OC.dim)
          }
        }

        VStack(alignment: .leading, spacing: 6) {
          Text("ACCENT").font(OC.meta(9)).tracking(1.2).foregroundStyle(OC.dim)
          HStack(spacing: 5) {
            ForEach(AccentTheme.presets, id: \.self) { hex in
              Button {
                model.setAccent(hex)
              } label: {
                Circle()
                  .fill(Color(hex: hex))
                  .frame(width: 21, height: 21)
                  .overlay(
                    Circle().strokeBorder(.white.opacity(model.accentHex == hex ? 0.9 : 0.08), lineWidth: 1.5)
                  )
              }
              .buttonStyle(.plain)
            }
          }
          HStack(spacing: 6) {
            Text("HUE").font(OC.meta(9)).foregroundStyle(OC.dim)
            Slider(value: Binding(
              get: { AccentTheme.hue(of: model.accentHex) },
              set: { model.setAccent(AccentTheme.hex(hue: $0)) }
            ), in: 0...1)
            .tint(OC.accent)
          }
        }

        if let push = PushRegistrar.shared {
          VStack(alignment: .leading, spacing: 5) {
            Text("NOTIFICATIONS").font(OC.meta(9)).tracking(1.2).foregroundStyle(OC.dim)
            Text(push.statusText)
              .font(OC.meta(10))
              .foregroundStyle(push.token == nil ? OC.weak : OC.ok)
              .fixedSize(horizontal: false, vertical: true)
            if push.token == nil {
              Button("Enable notifications") {
                Task { await push.enable() }
              }
              .font(OC.meta(10))
              .buttonStyle(OCOutlineButtonStyle(tint: OC.accent))
            } else {
              Text("Token sent to iPhone").font(OC.meta(9)).foregroundStyle(OC.dim)
            }
          }
        }

        Button {
          Task { await model.refresh(force: true) }
        } label: {
          Label("Refresh now", systemImage: "arrow.clockwise")
        }
        .buttonStyle(OCOutlineButtonStyle(tint: OC.text.opacity(0.7)))

        Button(role: .destructive) { confirmUnpair = true } label: {
          Label("Unpair", systemImage: "minus.circle")
        }
        .buttonStyle(OCOutlineButtonStyle(tint: OC.danger.opacity(0.85)))
        .confirmationDialog("Unpair this server?", isPresented: $confirmUnpair) {
          Button("Unpair", role: .destructive) {
            model.disconnect()
            dismiss()
          }
        }
      }
      .padding(.horizontal, 2)
    }
    .background(OC.canvas)
  }
}

enum RelativeTime {
  static func short(_ date: Date) -> String {
    let seconds = max(0, Date().timeIntervalSince(date))
    if seconds < 45 { return "now" }
    if seconds < 3600 { return "\(Int(seconds / 60))m" }
    if seconds < 86_400 { return "\(Int(seconds / 3600))h" }
    return "\(Int(seconds / 86_400))d"
  }
}

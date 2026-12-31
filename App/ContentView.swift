import SwiftUI
import UIKit

struct ContentView: View {
  @Bindable var model: PhoneModel
  @State private var showPaste = false
  @State private var showScan = false
  @State private var showManual = false
  @Environment(\.scenePhase) private var scenePhase
  @State private var path: [PhoneRoute] = []
  @State private var openCodeMissing = false
  @State private var navigationReady = false

  var body: some View {
    NavigationStack(path: $path) {
      Group {
        if model.isConfigured {
          configuredList
        } else {
          onboardingList
        }
      }
      .navigationTitle("OpenWatch")
      .navigationBarTitleDisplayMode(.large)
      .navigationDestination(for: PhoneRoute.self) { route in
        destination(for: route)
      }
    }
    .sheet(isPresented: $showPaste) {
      PastePairingView(model: model)
    }
    .sheet(isPresented: $showScan) {
      ScanPairingView(model: model)
    }
    .sheet(isPresented: $showManual) {
      ManualPairingView(model: model)
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background {
        if model.isConfigured { model.scheduleBackgroundRefresh() }
        return
      }
      // Coming back from the background is the cheap moment to re-check every
      // stored address, so a new LAN lease reconnects without re-pairing.
      guard phase == .active else { return }
      Task { await model.refreshPushSettings() }
      guard model.isConfigured else { return }
      Task { await model.verify() }
    }
    .onAppear {
      #if DEBUG
      if ProcessInfo.processInfo.environment["OC_RESTORE_TEST"] == "1" {
        Task { await model.restoreFromWatch() }
      }
      if ProcessInfo.processInfo.environment["OC_DEMO_LOG"] == "1" {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
          path.append(.watchLog)
        }
      }
      if ProcessInfo.processInfo.environment["OC_DEMO_WIDGETS"] == "1" {
        Task { await LiveActivityController.sync(.demo, enabled: true) }
      }
      if let id = ProcessInfo.processInfo.environment["OC_OPEN_SESSION"], !id.isEmpty {
        openSession(id)
      }
      #endif
      if let id = SessionRouter.shared.take() {
        openSession(id)
      }
      DispatchQueue.main.async {
        navigationReady = true
      }
      Task { await model.refreshPushSettings() }
      if model.isConfigured { Task { await model.refreshNow() } }
    }
    .onOpenURL { url in
      guard url.scheme == "ocwatch" else { return }
      if url.host == "opencode" {
        let parts = url.pathComponents.filter { $0 != "/" }
        let sessionID = parts.count >= 2 && parts[0] == "session" ? parts[1] : nil
        handOffToOpenCode(sessionID: sessionID)
        return
      }
      if url.host == "session", let id = url.pathComponents.dropFirst().first, !id.isEmpty {
        openSession(id)
      }
    }
    .alert("OpenCode isn’t installed", isPresented: $openCodeMissing) {
      Button("OK", role: .cancel) {}
    } message: {
      Text("Install the OpenCode app to open chats there, or keep using the session screen in OpenWatch.")
    }
    .onReceive(NotificationCenter.default.publisher(for: .openCodeSessionRequested)) { _ in
      if let id = SessionRouter.shared.take() {
        openSession(id)
      }
    }
  }

  @ViewBuilder
  private func destination(for route: PhoneRoute) -> some View {
    switch route {
    case .sessions:
      PhoneSessionsView(model: model)
    case .watch:
      WatchDetailView(model: model)
    case .server:
      ServerDetailView(model: model)
    case .notifications:
      NotificationsDetailView(model: model)
    case .refresh:
      RefreshDetailView(model: model)
    case .appearance:
      AppearanceDetailView(model: model)
    case .tokenPass:
      TokenPassDetailView(model: model)
    case .watchLog:
      WatchLogView(events: model.watchEvents) {
        model.clearWatchLog()
      }
    case let .session(id):
      PhoneSessionDetailView(sessionID: id, config: model.config)
    }
  }

  // MARK: Configured list

  private var configuredList: some View {
    List {
      Section {
        NavigationLink(value: PhoneRoute.sessions) {
          SettingsRow(
            icon: "bubble.left.and.bubble.right.fill",
            tint: OCPhone.accent,
            glyph: .black,
            title: "Sessions"
          )
        }
        NavigationLink(value: PhoneRoute.watch) {
          SettingsRow(
            icon: "applewatch",
            tint: .gray,
            title: "Apple Watch",
            value: watchValue
          )
        }
        NavigationLink(value: PhoneRoute.server) {
          SettingsRow(
            icon: "server.rack",
            tint: .blue,
            title: "Server",
            value: statusText
          )
        }
      }

      Section("General") {
        NavigationLink(value: PhoneRoute.notifications) {
          SettingsRow(
            icon: "bell.badge.fill",
            tint: .red,
            title: "Notifications",
            value: notificationsValue
          )
        }
        Toggle(isOn: Binding(
          get: { model.liveActivityEnabled },
          set: { model.setLiveActivity($0) }
        )) {
          HStack(spacing: 12) {
            SettingsIcon(systemName: "dot.radiowaves.left.and.right", tint: .indigo)
            Text("Live Activity")
              .font(.body)
          }
        }
        .tint(OCPhone.accent)

        NavigationLink(value: PhoneRoute.refresh) {
          SettingsRow(
            icon: "arrow.clockwise",
            tint: .teal,
            title: "Refresh",
            value: model.cadence.label
          )
        }
        NavigationLink(value: PhoneRoute.appearance) {
          SettingsRow(
            icon: "paintpalette.fill",
            tint: OCPhone.accent,
            glyph: .black,
            title: "Appearance"
          )
        }
      }

      Section("Usage") {
        NavigationLink(value: PhoneRoute.tokenPass) {
          SettingsRow(
            icon: "bolt.fill",
            tint: .orange,
            title: "Token Pass",
            value: tokenPassValue
          )
        }
      }

      Section {
        NavigationLink(value: PhoneRoute.watchLog) {
          SettingsRow(
            icon: "exclamationmark.triangle.fill",
            tint: .gray,
            title: "Watch Log",
            value: watchLogValue
          )
        }
      } header: {
        Text("Support")
      } footer: {
        Text("OpenWatch \(AppBuild.display)")
      }
    }
    .listStyle(.insetGrouped)
  }

  private var watchValue: String {
    if !model.watch.supported { return "Unavailable" }
    if model.watch.reachable { return "Connected" }
    if !model.watch.paired { return "Not Paired" }
    if !model.watch.installed { return "Not Installed" }
    if model.watch.activationError != nil { return "Connecting…" }
    return "Not Nearby"
  }

  private var statusText: String {
    switch model.status {
    case .connected: "Connected"
    case .failed: "Offline"
    case .checking: "Checking…"
    case .idle: "Not Paired"
    }
  }

  private var notificationsValue: String {
    switch model.pushAuthorization {
    case .authorized, .provisional, .ephemeral: "On"
    case .denied, .notDetermined: "Off"
    @unknown default: "Off"
    }
  }

  private var tokenPassValue: String {
    if let usage = model.usage {
      var parts: [String] = []
      if let window = usage.window {
        parts.append("5h \(percent(window.fractionUsed))")
      }
      if let monthly = usage.passFraction {
        parts.append("mo \(percent(monthly))")
      }
      if parts.isEmpty, let remaining = usage.passRemainingUSD {
        parts.append(money(remaining))
      }
      if !parts.isEmpty { return parts.joined(separator: " · ") }
      if let balance = usage.balanceUSD { return money(balance) }
      return "Connected"
    }
    if model.hasUsageKey {
      return model.usageBusy ? "Fetching…" : "Connected"
    }
    return "Not Connected"
  }

  private var watchLogValue: String? {
    model.watchEvents.isEmpty ? nil : "\(model.watchEvents.count)"
  }

  private func percent(_ value: Double) -> String {
    "\(Int((value * 100).rounded()))%"
  }

  private func money(_ value: Double) -> String {
    String(format: "$%.2f", value)
  }

  // MARK: Onboarding list

  private var onboardingList: some View {
    List {
      Section {
        VStack(spacing: 10) {
          OpenWatchMark(showsBackground: true)
            .frame(width: 64, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

          Text("Your sessions, on your wrist.")
            .font(.title3.weight(.semibold))
          Text("Pair with OpenCode on your Mac.")
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
      }

      Section("Get Started") {
        onboardingStep(1, "Run ", code: "opencode pair", " on your Mac.")
        onboardingStep(2, "Scan the QR code or paste the pairing link.")
        onboardingStep(3, "Open OpenWatch on your Apple Watch.")
      }

      Section {
        Button {
          showScan = true
        } label: {
          SettingsRow(
            icon: "qrcode.viewfinder",
            tint: OCPhone.accent,
            glyph: .black,
            title: "Scan QR Code",
            titleColor: OCPhone.accent
          )
        }
        Button {
          showPaste = true
        } label: {
          SettingsRow(
            icon: "doc.on.clipboard",
            tint: .blue,
            title: "Paste Pairing Link",
            titleColor: OCPhone.accent
          )
        }
        Button {
          Task { await model.restoreFromWatch() }
        } label: {
          SettingsRow(
            icon: "applewatch",
            tint: .green,
            title: model.restoring ? "Asking Watch…" : "Restore from Watch",
            titleColor: OCPhone.accent
          )
        }
        .disabled(model.restoring)
        Button {
          showManual = true
        } label: {
          SettingsRow(
            icon: "keyboard",
            tint: .gray,
            title: "Set Up Manually",
            titleColor: OCPhone.accent
          )
        }
      } footer: {
        VStack(alignment: .leading, spacing: 6) {
          if let error = model.restoreError {
            Text(error).foregroundStyle(OCPhone.danger)
          }
          Text("OpenWatch \(AppBuild.display)")
        }
      }
    }
    .listStyle(.insetGrouped)
  }

  private func onboardingStep(_ number: Int, _ first: String, code: String? = nil, _ rest: String = "") -> some View {
    HStack(alignment: .center, spacing: 12) {
      Text("\(number)")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(OCPhone.accent)
        .frame(width: 24, height: 24)
        .background(Circle().fill(OCPhone.accent.opacity(0.15)))
      Group {
        if let code {
          (Text(first) + Text(code).font(.callout.monospaced()) + Text(rest))
        } else {
          Text(first + rest)
        }
      }
      .font(.body)
      .foregroundStyle(.primary)
      .fixedSize(horizontal: false, vertical: true)
    }
    .frame(minHeight: 40)
  }

  // MARK: Deep links

  /// Widgets and Live Activities can only launch their containing app, so the
  /// phone Live Activity hands OpenWatch a session URL and OpenWatch bounces
  /// it to the OpenCode app. If OpenCode is missing, fall back to the
  /// in-app session screen for that session.
  private func handOffToOpenCode(sessionID: String?) {
    let target = SessionDeepLink.openCode(sessionID: sessionID)
    UIApplication.shared.open(target, options: [:]) { success in
      guard !success else { return }
      Task { @MainActor in
        if let sessionID {
          openSession(sessionID)
        } else {
          openCodeMissing = true
        }
      }
    }
  }

  /// Push a session after the navigation stack has installed its destination,
  /// so cold-launch deep links land reliably.
  private func openSession(_ id: String) {
    if navigationReady {
      if path.last != .session(id) {
        path.append(.session(id))
      }
    } else {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
        if path.last != .session(id) {
          path.append(.session(id))
        }
      }
    }
  }
}

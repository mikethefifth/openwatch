import BackgroundTasks
import Foundation
import Observation
import UIKit
import UserNotifications
import WidgetKit

@MainActor
@Observable
final class PhoneModel {
  enum Status: Equatable {
    case idle
    case checking
    case connected
    case failed(String)
  }

  private(set) var config: ServerConfig?
  private(set) var info: ServerInfo?
  var status: Status = .idle
  var watch: WatchState = .init()
  var pairing = false
  var pairingError: String?
  var sentToWatchAt: Date?
  var watchEvents: [WatchEvent] = []
  var pushToken: String? = UserDefaults.standard.string(forKey: "watch.push.token")
  var notificationsEnabled: Bool = UserDefaults.standard.object(forKey: "watch.push.enabled") as? Bool ?? true
  /// While the Mac is quiet after a desktop reply, the card says until when.
  var quietUntil: Date?
  var notificationsBusy = false
  var notificationsError: String?
  var testPushBusy = false
  var testPushSentAt: Date?
  var testPushError: String?
  var tokenSyncBusy = false
  var tokenSyncStatus: String?
  var tokenSyncError: String?
  var restoring = false
  var restoreError: String?
  var cadence: RefreshCadence = .current
  var usage: VercelUsage?
  var usageBusy = false
  var usageError: String?
  var usageKeyDraft = ""
  var signInBusy = false
  var pendingOAuth: VercelCredential?
  var oauthTeams: [VercelTeam] = []
  var liveActivityEnabled: Bool = UserDefaults.standard.object(forKey: "phone.liveActivity.enabled") as? Bool ?? true
  var pushAuthorization: UNAuthorizationStatus = .notDetermined
  var phonePushToken: String? = UserDefaults.standard.string(forKey: "phone.push.token")
  var pushBusy = false
  var pushError: String?
  var localTestSentAt: Date?
  var macPhonePushReady = false
  var macTestSentAt: Date?

  let sync = WatchSync()
  private var verifying = false
  private var relayCache: (WatchSnapshot, Date)?
  private var pollTask: Task<Void, Never>?
  private var lastUsageFetch: Date?
  private var lastUploadedStartToken: String?
  private var lastUploadedActivityTokens: [String: String] = [:]

  init() {
    config = ServerStore.load()
    watchEvents = WatchEventLog.load()
    cadence = .current
    usage = VercelUsageStore.load()
    #if DEBUG
    if watchEvents.isEmpty, ProcessInfo.processInfo.environment["OC_DEMO_LOG"] == "1" {
      watchEvents = [
        WatchEvent(
          kind: "form",
          message: "Expected string array for form field: q0",
          detail: "Upgrade billing API"
        )
      ]
    }
    #endif
    #if DEBUG
    if let url = ProcessInfo.processInfo.environment["OC_DEV_URL"],
       let token = ProcessInfo.processInfo.environment["OC_DEV_TOKEN"] {
      let seeded = ServerConfig(name: "Local", urls: [url], token: token)
      if config?.urls.first != url || config?.token != token {
        ServerStore.save(seeded)
        config = seeded
      }
    }
    #endif
    sync.onEvents = { [weak self] events in
      self?.watchEvents = events
    }
    sync.onPushToken = { [weak self] token in
      self?.pushToken = token
      UserDefaults.standard.set(token, forKey: "watch.push.token")
    }
    sync.onAccent = { hex in
      // Picked on the Watch; adopt it here so both screens match.
      AccentStore.shared.set(hex)
    }
    sync.snapshotProvider = { [weak self] in
      await self?.relaySnapshotData()
    }
    sync.onChange = { [weak self] state in
      // Only project the connection state here. Sending from this callback
      // recursed: send -> deliver -> refresh -> onChange -> send -> …
      self?.watch = state
      if let sentAt = state.lastContextAt {
        self?.sentToWatchAt = sentAt
      }
    }
    sync.activate()
    PhoneRuntime.model = self
    LiveActivityController.observePushTokens()
    if config != nil {
      Task { await verify() }
      Task { await loadNotificationsState() }
      if hasUsageKey { Task { await refreshUsage() } }
    }
    Task { await refreshPushSettings() }
    startPolling()
    #if DEBUG
    if ProcessInfo.processInfo.environment["OC_DEMO_WIDGETS"] == "1" {
      let demo = PhoneGlance.demo
      PhoneGlanceStore.save(demo)
      VercelUsageStore.save(.demo)
      usage = .demo
      WidgetCenter.shared.reloadAllTimelines()
    }
    #endif
  }

  var isConfigured: Bool { config != nil }

  func verify() async {
    guard let config, !verifying else { return }
    verifying = true
    defer { verifying = false }
    status = .checking
    if let resolved = await OpenCodeAPI.connect(config) {
      self.config = resolved.config
      info = resolved.info
      status = .connected
      ServerStore.save(resolved.config)
      sync.send(resolved.config)
      sentToWatchAt = Date()
      await refreshNow()
      await uploadPhonePushToken()
      await uploadLiveActivityTokensIfNeeded()
      if let usage { sync.sendUsage(WatchUsage(usage), force: true) }
    } else {
      status = .failed("Couldn’t reach \(config.displayAddress)")
      markOffline()
    }
  }

  func pair(_ target: PairingTarget) async {
    pairing = true
    pairingError = nil
    defer { pairing = false }

    guard let (config, info) = await PairingLink.redeem(target) else {
      pairingError = "That pairing code didn’t work. Run \(opencodePairCommand) again and scan the new code."
      return
    }
    adopt(config, info: info)
  }

  func saveManual(url: String, username: String, token: String) async -> String? {
    let config = ServerConfig(
      name: URLComponents(string: url)?.host ?? "OpenCode",
      urls: [url],
      username: username.isEmpty ? "opencode" : username,
      token: token
    )
    guard let resolved = await OpenCodeAPI.connect(config) else {
      return "Couldn’t reach that server. Check the address and token."
    }
    adopt(resolved.config, info: resolved.info)
    return nil
  }

  private func adopt(_ config: ServerConfig, info: ServerInfo?) {
    var config = config
    // The name in the pairing link (the person's label) wins over the Mac's
    // own hostname; fall back to the hostname when the link didn't carry one.
    if config.name.isEmpty || config.name == "OpenCode",
       let host = info?.hostname, !host.isEmpty {
      config.name = host.replacingOccurrences(of: ".local", with: "")
    }
    self.config = config
    self.info = info
    status = .connected
    ServerStore.save(config)
    sync.send(config)
    sentToWatchAt = Date()
  }

  /// Recovery when this phone has no config but the Watch still does: pull the
  /// Watch's copy, adopt it, then verify and merge the addresses it advertises.
  func restoreFromWatch() async {
    guard !restoring, config == nil else { return }
    restoring = true
    restoreError = nil
    defer { restoring = false }
    guard let restored = await sync.requestConfig() else {
      restoreError = sync.state.reachable
        ? "The Watch didn’t hand over its setup. Try again."
        : "Bring the Watch close and open OpenWatch on it, then try again."
      return
    }
    adopt(restored, info: nil)
    await verify()
  }

  func unpair() {
    ServerStore.clear()
    config = nil
    info = nil
    status = .idle
    sentToWatchAt = nil
    PhoneGlanceStore.clear()
    WidgetCenter.shared.reloadAllTimelines()
    Task { await LiveActivityController.endAll() }
  }

  /// The Watch asks for this over WatchConnectivity. A short cache keeps a
  /// 15s Watch cadence from turning into a full server read every time.
  private func relaySnapshotData() async -> (snapshot: Data, config: Data?)? {
    guard let config else { return nil }
    if let (cached, at) = relayCache, Date().timeIntervalSince(at) < 8,
       let data = try? JSONEncoder().encode(cached) {
      return (data, try? JSONEncoder().encode(config))
    }
    guard let result = try? await SnapshotService.load(config: config) else { return nil }
    relayCache = (result.snapshot, Date())
    guard let data = try? JSONEncoder().encode(result.snapshot) else { return nil }
    // Hand over the resolved config (working address first) so the Watch's
    // direct actions use the route the phone just proved.
    return (data, try? JSONEncoder().encode(result.config))
  }

  func setNotifications(_ enabled: Bool) {
    guard !notificationsBusy else { return }
    let previous = notificationsEnabled
    notificationsEnabled = enabled
    notificationsError = nil
    notificationsBusy = true
    Task {
      do {
        guard let config else { throw APIError.noAddress }
        let actual = try await OpenCodeAPI(config: config).setWatchPush(enabled: enabled)
        notificationsEnabled = actual
        UserDefaults.standard.set(actual, forKey: "watch.push.enabled")
      } catch {
        notificationsEnabled = previous
        notificationsError = "Couldn’t update notifications"
      }
      notificationsBusy = false
    }
  }

  func sendTestPush() {
    guard !testPushBusy else { return }
    testPushBusy = true
    testPushSentAt = nil
    testPushError = nil
    Task {
      do {
        guard let config else { throw APIError.noAddress }
        try await OpenCodeAPI(config: config).sendTestPush()
        testPushSentAt = Date()
      } catch {
        testPushError = error.localizedDescription
      }
      testPushBusy = false
    }
  }

  /// Hands the token the Watch just sent us to the Mac. Without this the Mac
  /// keeps pushing to the previous install's token and APNs answers 410.
  func updateMacToken() {
    guard !tokenSyncBusy, let token = pushToken, !token.isEmpty else { return }
    tokenSyncBusy = true
    tokenSyncStatus = nil
    tokenSyncError = nil
    Task {
      do {
        guard let config else { throw APIError.noAddress }
        try await OpenCodeAPI(config: config).setWatchPushToken(token)
        tokenSyncStatus = "The Mac is using this Watch’s token"
      } catch {
        tokenSyncError = error.localizedDescription
      }
      tokenSyncBusy = false
    }
  }

  func clearMacToken() {
    guard !tokenSyncBusy else { return }
    tokenSyncBusy = true
    tokenSyncStatus = nil
    tokenSyncError = nil
    Task {
      do {
        guard let config else { throw APIError.noAddress }
        try await OpenCodeAPI(config: config).clearWatchPushToken()
        tokenSyncStatus = "Removed the token from the Mac"
      } catch {
        tokenSyncError = error.localizedDescription
      }
      tokenSyncBusy = false
    }
  }

  private func loadNotificationsState() async {
    guard let config else { return }
    if let status = try? await OpenCodeAPI(config: config).watchPushStatus() {
      notificationsEnabled = status.enabled
      quietUntil = status.quietUntil
      UserDefaults.standard.set(status.enabled, forKey: "watch.push.enabled")
    }
  }

  var accentHex: String { AccentStore.shared.hex }

  func setAccent(_ hex: String) {
    AccentStore.shared.set(hex)
    sync.sendAccent(AccentStore.shared.hex)
  }

  func resetAccent() {
    AccentStore.shared.reset()
    sync.sendAccent(AccentStore.shared.hex)
  }

  func setCadence(_ value: RefreshCadence) {
    cadence = value
    RefreshCadence.save(value)
    sync.sendCadence(value.rawValue)
  }

  func clearWatchLog() {
    WatchEventLog.clear()
    watchEvents = []
  }

  func resendToWatch() {
    guard let config else { return }
    sync.send(config)
    sentToWatchAt = Date()
  }

  var opencodePairCommand: String { "opencode pair" }

  // MARK: Widgets, Live Activity and Vercel Token Pass

  /// The phone's own read of the same snapshot the Watch shows, written to
  /// the app group for the home/lock-screen widgets and the Live Activity.
  func refreshNow() async {
    guard let config else { return }
    do {
      let result = try await SnapshotService.load(config: config)
      if result.config != config {
        self.config = result.config
        ServerStore.save(result.config)
      }
      let glance = PhoneGlance.build(from: result.snapshot, serverName: result.config.displayName, connected: true)
      PhoneGlanceStore.save(glance)
      WidgetCenter.shared.reloadAllTimelines()
      await LiveActivityController.sync(glance, enabled: liveActivityEnabled)
    } catch {
      markOffline()
    }
  }

  private func markOffline() {
    var glance = PhoneGlanceStore.load()
    guard glance.updatedAt != .distantPast, glance.connected else { return }
    glance.connected = false
    PhoneGlanceStore.save(glance)
    WidgetCenter.shared.reloadAllTimelines()
  }

  private func startPolling() {
    guard pollTask == nil else { return }
    pollTask = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(20))
        guard let self, self.config != nil else { continue }
        await self.refreshNow()
        if self.hasUsageKey, Date().timeIntervalSince(self.lastUsageFetch ?? .distantPast) > 55 {
          await self.refreshUsage()
        }
        await self.uploadLiveActivityTokensIfNeeded()
        if self.phonePushToken != nil, !self.macPhonePushReady {
          await self.uploadPhonePushToken()
        }
      }
    }
  }

  /// True when any credential (Vercel sign-in or API key) is stored.
  var hasUsageKey: Bool { VercelCredentialStore.load() != nil }

  var usageAccount: String? { VercelCredentialStore.load()?.accountLabel }

  var usageIsOAuth: Bool { VercelCredentialStore.load()?.kind == .oauth }

  func saveUsageKey() async {
    let key = usageKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !key.isEmpty else { return }
    VercelCredentialStore.save(.apiKey(key))
    usageKeyDraft = ""
    await refreshUsage()
  }

  /// Sign in with Vercel (PKCE, loopback callback). Adopts the team straight
  /// away when the account belongs to one; otherwise shows a team picker.
  func signInWithVercel() async {
    guard !signInBusy else { return }
    signInBusy = true
    usageError = nil
    pendingOAuth = nil
    oauthTeams = []
    defer { signInBusy = false }
    do {
      let result = try await VercelSignIn.run()
      if result.teams.count == 1, let team = result.teams.first {
        try await adoptOAuth(result.credential, team: team)
      } else if result.teams.isEmpty {
        throw VercelOAuthError.message("No Vercel team is available for this account.")
      } else {
        pendingOAuth = result.credential
        oauthTeams = result.teams
      }
    } catch {
      usageError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
  }

  func chooseTeam(_ team: VercelTeam) async {
    guard let pendingOAuth, !signInBusy else { return }
    signInBusy = true
    usageError = nil
    defer { signInBusy = false }
    do {
      try await adoptOAuth(pendingOAuth, team: team)
    } catch {
      usageError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
  }

  private func adoptOAuth(_ credential: VercelCredential, team: VercelTeam) async throws {
    var adopted = credential
    adopted.teamID = team.id
    adopted.teamName = team.displayName
    VercelCredentialStore.save(adopted)
    pendingOAuth = nil
    oauthTeams = []
    await refreshUsage()
  }

  func clearUsageKey() {
    VercelCredentialStore.clear()
    VercelUsageStore.clear()
    usage = nil
    usageError = nil
    pendingOAuth = nil
    oauthTeams = []
    lastUsageFetch = nil
    WidgetCenter.shared.reloadAllTimelines()
  }

  /// Reads `/v1/credits` with whichever credential is stored. A Vercel OAuth
  /// token is refreshed when it is about to expire or the endpoint answers 401.
  func refreshUsage() async {
    guard var credential = VercelCredentialStore.load() else {
      usage = nil
      return
    }
    guard !usageBusy else { return }
    usageBusy = true
    usageError = nil
    defer { usageBusy = false }
    do {
      if credential.kind == .oauth, credential.isExpired {
        credential = try await VercelOAuth.refresh(credential)
        VercelCredentialStore.save(credential)
      }
      let fresh: VercelUsage
      do {
        fresh = try await VercelUsageClient.fetch(credential: credential)
      } catch VercelUsageError.badStatus(401) where credential.kind == .oauth {
        credential = try await VercelOAuth.refresh(credential)
        VercelCredentialStore.save(credential)
        fresh = try await VercelUsageClient.fetch(credential: credential)
      }
      usage = fresh
      lastUsageFetch = Date()
      VercelUsageStore.save(fresh)
      WidgetCenter.shared.reloadAllTimelines()
      sync.sendUsage(WatchUsage(fresh))
    } catch VercelOAuthError.reauthRequired {
      VercelCredentialStore.clear()
      VercelUsageStore.clear()
      usage = nil
      usageError = "Your Vercel session expired. Sign in again."
      WidgetCenter.shared.reloadAllTimelines()
    } catch {
      usageError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
  }

  func setLiveActivity(_ enabled: Bool) {
    liveActivityEnabled = enabled
    UserDefaults.standard.set(enabled, forKey: "phone.liveActivity.enabled")
    let glance = PhoneGlanceStore.load()
    Task { await LiveActivityController.sync(glance, enabled: enabled) }
    if enabled && glance.connected && !glance.isClear {
      Task { await refreshNow() }
    }
  }

  // MARK: Phone notifications, background refresh

  func refreshPushSettings() async {
    let settings = await UNUserNotificationCenter.current().notificationSettings()
    pushAuthorization = settings.authorizationStatus
  }

  /// Asks for notification permission, then registers with APNs. Delivery
  /// from the paired Mac is described in docs/phone-push.md.
  func enablePhoneNotifications() async {
    guard !pushBusy else { return }
    pushBusy = true
    pushError = nil
    defer { pushBusy = false }
    do {
      let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
      await refreshPushSettings()
      guard granted else {
        pushError = "Notifications are off for OpenWatch in Settings."
        return
      }
      UIApplication.shared.registerForRemoteNotifications()
    } catch {
      pushError = error.localizedDescription
    }
  }

  func didRegisterPushToken(_ token: String) {
    phonePushToken = token
    pushError = nil
    localTestSentAt = nil
    UserDefaults.standard.set(token, forKey: "phone.push.token")
    pushAuthorization = .authorized
    Task { await uploadPhonePushToken() }
  }

  /// Best-effort hand-off of the phone token to the paired Mac's relay-hook
  /// (personal fork). An older hook without the phone RPC just leaves this off.
  private func uploadPhonePushToken() async {
    guard let config, let token = phonePushToken, !token.isEmpty else { return }
    do {
      try await OpenCodeAPI(config: config).registerPhonePushToken(token)
      macPhonePushReady = true
    } catch {
      macPhonePushReady = false
    }
  }

  /// Hands ActivityKit's tokens to the Mac whenever they change, and drops
  /// tokens for activities that have ended.
  private func uploadLiveActivityTokensIfNeeded() async {
    guard let config else { return }
    let store = LiveActivityTokens.shared
    let start = store.startToken
    let current = store.activityTokens
    let removed = lastUploadedActivityTokens.keys.filter { current[$0] == nil }
    guard start != lastUploadedStartToken || current != lastUploadedActivityTokens else { return }
    guard start != nil || !current.isEmpty || !removed.isEmpty else { return }
    do {
      try await OpenCodeAPI(config: config).setLiveActivityPushTokens(
        startToken: start,
        tokens: current,
        remove: Array(removed)
      )
      lastUploadedStartToken = start
      lastUploadedActivityTokens = current
    } catch {
      // The Mac may not have the updated hook yet; the next poll retries.
    }
  }

  /// Asks the Mac to send a real APNs alert to this iPhone.
  func sendMacPhoneTest() async {
    guard let config else { return }
    pushError = nil
    do {
      try await OpenCodeAPI(config: config).sendPhoneTestPush()
      macTestSentAt = Date()
    } catch {
      pushError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
  }

  func didFailPushRegistration(_ message: String) {
    pushError = message
  }

  /// Posts a local notification for the most interesting session three
  /// seconds from now, to check banners and the session deep link without a
  /// server sending anything. It carries the same `sessionID` key as a push.
  func sendLocalTestNotification() {
    let glance = PhoneGlanceStore.load()
    let title: String
    let body: String
    let sessionID: String
    if let need = glance.needsYou.first {
      title = "\(need.title) needs you"
      body = need.request
      sessionID = need.id
    } else if let work = glance.working.first {
      title = work.title
      body = work.preview ?? "Still working"
      sessionID = work.id
    } else {
      title = "OpenWatch test"
      body = "Notifications are working. Tap to open the app."
      sessionID = ""
    }
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    if !sessionID.isEmpty { content.userInfo = ["sessionID": sessionID] }
    let request = UNNotificationRequest(
      identifier: "phone.test.\(UUID().uuidString)",
      content: content,
      trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
    )
    Task {
      do {
        try await UNUserNotificationCenter.current().add(request)
        localTestSentAt = Date()
      } catch {
        pushError = error.localizedDescription
      }
    }
  }

  /// Asks iOS for an opportunistic background refresh; called when the app
  /// enters the background and again when a refresh task completes.
  func scheduleBackgroundRefresh() {
    let request = BGAppRefreshTaskRequest(identifier: PhoneAppDelegate.refreshTaskID)
    request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
    try? BGTaskScheduler.shared.submit(request)
  }
}

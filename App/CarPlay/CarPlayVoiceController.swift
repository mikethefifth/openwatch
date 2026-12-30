import CarPlay
import UIKit

/// CarPlay side of OpenWatch: a voice-first conversational surface for the
/// `com.apple.developer.carplay-voice-based-conversation` category.
///
/// The root template is a `CPVoiceControlTemplate` (idle → listening →
/// thinking → speaking). Launching the app starts a conversation with a
/// working session straight away: it announces which session it will message,
/// listens for a prompt, sends it to the paired OpenCode server, reads the
/// agent's reply back, then listens again for a follow-up.
///
/// Voice commands: "stop" interrupts the session, "next session" cycles
/// between working sessions, "sessions" opens a list, "status" reads the last
/// reply. Everything else is sent as the prompt.
@MainActor
final class CarPlayVoiceController: NSObject {
  private enum StateID {
    static let idle = "idle"
    static let listening = "listening"
    static let thinking = "thinking"
    static let speaking = "speaking"
  }

  private weak var interfaceController: CPInterfaceController?
  private let voice = CarPlayVoiceEngine()
  private var voiceTemplate: CPVoiceControlTemplate?
  private var config: ServerConfig?
  /// Working sessions, the ones the conversation cycles through.
  private var sessions: [PhoneGlance.Working] = []
  /// Recent sessions shown in the Sessions list.
  private var allSessions: [PhoneGlance.Working] = []
  private var targetIndex = 0
  private var pinnedSessionID: String?
  private var isConnected = false
  private var conversation: Task<Void, Never>?

  private var currentTarget: PhoneGlance.Working? {
    guard sessions.indices.contains(targetIndex) else { return nil }
    return sessions[targetIndex]
  }

  // MARK: Scene lifecycle

  func connect(_ interfaceController: CPInterfaceController) {
    self.interfaceController = interfaceController
    interfaceController.delegate = self
    isConnected = true
    let template = makeVoiceTemplate()
    voiceTemplate = template
    interfaceController.setRootTemplate(template, animated: false) { [weak self] _, _ in
      Task { @MainActor in self?.startConversation() }
    }
  }

  func disconnect() {
    isConnected = false
    conversation?.cancel()
    conversation = nil
    voice.shutdown()
    interfaceController?.delegate = nil
    interfaceController = nil
    voiceTemplate = nil
  }

  // MARK: Templates

  private func makeVoiceTemplate() -> CPVoiceControlTemplate {
    let symbol = UIImage.SymbolConfiguration(pointSize: 56, weight: .medium)
    let idle = CPVoiceControlState(
      identifier: StateID.idle,
      titleVariants: ["OpenWatch", "Say a prompt for your session", "Tap Talk to start"],
      image: UIImage(systemName: "mic.fill", withConfiguration: symbol),
      repeats: false
    )
    let listening = CPVoiceControlState(
      identifier: StateID.listening,
      titleVariants: ["Listening…", "Listening", "Go ahead"],
      image: UIImage(systemName: "waveform", withConfiguration: symbol),
      repeats: false
    )
    let thinking = CPVoiceControlState(
      identifier: StateID.thinking,
      titleVariants: ["Sending to OpenCode…", "Working…", "Sending"],
      image: UIImage(systemName: "ellipsis.bubble.fill", withConfiguration: symbol),
      repeats: false
    )
    let speaking = CPVoiceControlState(
      identifier: StateID.speaking,
      titleVariants: ["OpenCode replied", "Speaking", "Reading the reply"],
      image: UIImage(systemName: "speaker.wave.2.fill", withConfiguration: symbol),
      repeats: false
    )
    if #available(iOS 26.4, *) {
      let talk = actionButton("Talk", symbol: "mic.fill") { [weak self] in self?.startConversation() }
      let list = actionButton("Sessions", symbol: "list.bullet") { [weak self] in self?.presentSessionList() }
      idle.actionButtons = [talk, list]
      listening.actionButtons = [list]
      thinking.actionButtons = [list]
      speaking.actionButtons = [list]
    }
    return CPVoiceControlTemplate(voiceControlStates: [idle, listening, thinking, speaking])
  }

  @available(iOS 26.4, *)
  private func actionButton(_ title: String, symbol: String, action: @escaping @MainActor () -> Void) -> CPButton {
    let button = CPButton(image: UIImage(systemName: symbol) ?? UIImage()) { _ in
      Task { @MainActor in action() }
    }
    button.title = title
    return button
  }

  private func setState(_ identifier: String) {
    guard let template = voiceTemplate, template.activeStateIdentifier != identifier else { return }
    template.activateVoiceControlState(withIdentifier: identifier)
  }

  // MARK: Conversation

  private func startConversation() {
    conversation?.cancel()
    conversation = Task { @MainActor [weak self] in
      guard let self else { return }
      await self.announceTarget()
      await self.listenLoop()
    }
  }

  /// Refreshes sessions, picks the target and says what it is about to do.
  private func announceTarget() async {
    guard isConnected else { return }
    guard let config = ServerStore.load() else {
      setState(StateID.idle)
      await speak("OpenWatch isn’t paired yet. Open the app on your iPhone to pair a server.")
      return
    }
    self.config = config
    setState(StateID.thinking)
    if let result = try? await SnapshotService.load(config: config) {
      if result.config != config {
        ServerStore.save(result.config)
        self.config = result.config
      }
      let ordered = result.snapshot.snapshots.sorted(by: SnapshotService.ordering)
      allSessions = ordered.prefix(12).map {
        PhoneGlance.Working(id: $0.id, title: $0.title, preview: $0.preview)
      }
      sessions = ordered.filter { $0.state == .working }.map {
        PhoneGlance.Working(id: $0.id, title: $0.title, preview: $0.preview)
      }
    } else if sessions.isEmpty {
      allSessions = PhoneGlanceStore.load().working
      sessions = allSessions
    }
    guard !Task.isCancelled, isConnected else { return }

    if let pinned = pinnedSessionID {
      if let index = sessions.firstIndex(where: { $0.id == pinned }) {
        targetIndex = index
      } else if let picked = allSessions.first(where: { $0.id == pinned }) {
        sessions = [picked]
        targetIndex = 0
      }
      pinnedSessionID = nil
    }
    if targetIndex >= sessions.count { targetIndex = 0 }

    guard let target = currentTarget else {
      setState(StateID.idle)
      await speak("No sessions are working right now. Say sessions to pick one.")
      return
    }
    setState(StateID.speaking)
    if sessions.count == 1 {
      await speak("Working on \(target.title). What should I tell it?")
    } else {
      await speak("\(sessions.count) sessions working. Sending to \(target.title). What should I tell it?")
    }
  }

  private func listenLoop() async {
    while !Task.isCancelled && isConnected {
      setState(currentTarget == nil ? StateID.idle : StateID.listening)
      let text: String
      do {
        text = try await voice.listen()
      } catch is CancellationError {
        return
      } catch {
        setState(StateID.idle)
        await speak((error as? LocalizedError)?.errorDescription ?? "I didn’t catch that. Tap Talk to try again.")
        return
      }
      guard !Task.isCancelled, isConnected else { return }
      let command = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
      guard !command.isEmpty else { continue }

      if Self.isStop(command) {
        await stopCurrent()
      } else if Self.isSessions(command) {
        presentSessionList()
        return
      } else if Self.isSwitch(command) {
        await switchTarget()
      } else if Self.isStatus(command) {
        await readStatus()
      } else {
        await sendPrompt(text)
      }
    }
  }

  private static func isStop(_ command: String) -> Bool {
    ["stop", "stop it", "stop the session", "stop the run", "cancel", "abort", "interrupt"].contains(command)
  }

  private static func isSessions(_ command: String) -> Bool {
    ["sessions", "open sessions", "list sessions", "show sessions", "pick a session", "change session"].contains(command)
  }

  private static func isSwitch(_ command: String) -> Bool {
    ["next", "next session", "next one", "switch session"].contains(command)
  }

  private static func isStatus(_ command: String) -> Bool {
    ["status", "what's it doing", "what is it doing", "read it", "read the reply", "what did it say"].contains(command)
  }

  // MARK: Actions

  private func sendPrompt(_ text: String) async {
    guard let config, let target = currentTarget else {
      setState(StateID.speaking)
      await speak("There’s no working session to send that to. Say sessions to pick one.")
      return
    }
    setState(StateID.thinking)
    let api = OpenCodeAPI(config: config)
    do {
      let before = (try? await api.messages(sessionID: target.id, limit: 8)) ?? []
      let baseline = before.first(where: { $0.type == "assistant" })?.id
      _ = try await api.prompt(sessionID: target.id, text: text)
      let reply = try await waitForReply(api: api, sessionID: target.id, baselineID: baseline)
      guard !Task.isCancelled, isConnected else { return }
      setState(StateID.speaking)
      if let reply, !reply.isEmpty {
        await speak(spoken(reply))
      } else {
        await speak("Sent. It’s still working.")
      }
    } catch is CancellationError {
      return
    } catch {
      setState(StateID.idle)
      await speak("I couldn’t send that. \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)")
    }
  }

  /// Polls until the agent writes something new and the run settles.
  private func waitForReply(api: OpenCodeAPI, sessionID: String, baselineID: String?) async throws -> String? {
    let deadline = Date().addingTimeInterval(75)
    var replySince: Date?
    var lastReply = ""
    while Date() < deadline {
      try Task.checkCancellation()
      try await Task.sleep(for: .seconds(1.5))
      let messages = (try? await api.messages(sessionID: sessionID, limit: 10)) ?? []
      let newest = messages.first(where: { $0.type == "assistant" && $0.id != baselineID })
      let running = (try? await api.session(id: sessionID))?.isRunning ?? false
      if let newest {
        let reply = SnapshotService.preview(from: [newest]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !reply.isEmpty {
          if replySince == nil || reply != lastReply {
            replySince = Date()
            lastReply = reply
          }
          let settled = replySince.map { Date().timeIntervalSince($0) > 5 } ?? false
          if !running || settled {
            return reply
          }
        } else if !running {
          return newest.toolLine
        }
      } else if !running {
        return nil
      }
    }
    return nil
  }

  private func stopCurrent() async {
    guard let config, let target = currentTarget else {
      await speak("No session is selected.")
      return
    }
    do {
      try await OpenCodeAPI(config: config).interrupt(sessionID: target.id)
      setState(StateID.speaking)
      await speak("Stopped \(target.title).")
    } catch {
      await speak("I couldn’t stop it. \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)")
    }
  }

  private func switchTarget() async {
    guard sessions.count > 1 else {
      await speak(currentTarget == nil ? "No sessions are working right now." : "That’s the only working session.")
      return
    }
    pinnedSessionID = nil
    targetIndex = (targetIndex + 1) % sessions.count
    if let target = currentTarget {
      setState(StateID.speaking)
      await speak("Now sending to \(target.title).")
    }
  }

  private func readStatus() async {
    guard let config, let target = currentTarget else {
      await speak("No session is selected.")
      return
    }
    let messages = (try? await OpenCodeAPI(config: config).messages(sessionID: target.id, limit: 10)) ?? []
    if let newest = messages.first(where: { $0.type == "assistant" }), let reply = replyText(newest) {
      setState(StateID.speaking)
      await speak(spoken(reply))
    } else {
      setState(StateID.speaking)
      await speak("Nothing yet from \(target.title).")
    }
  }

  /// Keeps the spoken reply short; the full text stays on the phone.
  private func spoken(_ text: String) -> String {
    let clean = SnapshotService.clean(text)
    if clean.count <= 420 { return clean }
    return String(clean.prefix(420)) + " … The rest is on your phone."
  }

  private func replyText(_ message: TranscriptMessage) -> String? {
    let prose = SnapshotService.preview(from: [message]).trimmingCharacters(in: .whitespacesAndNewlines)
    if !prose.isEmpty { return prose }
    return message.toolLine
  }

  private func speak(_ text: String) async {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      voice.speak(text) { continuation.resume() }
    }
  }

  // MARK: Sessions list

  private func presentSessionList() {
    conversation?.cancel()
    conversation = nil
    voice.cancelListening()
    let source = allSessions.isEmpty ? sessions : allSessions
    var items: [CPListItem] = []
    for session in source {
      let item = CPListItem(text: session.title, detailText: session.preview)
      item.handler = { [weak self] _, completion in
        self?.pinnedSessionID = session.id
        self?.interfaceController?.popTemplate(animated: true, completion: nil)
        completion()
      }
      items.append(item)
    }
    if items.isEmpty {
      items = [CPListItem(text: "No sessions yet", detailText: "Start one in the OpenWatch app or on your Mac.")]
    }
    let list = CPListTemplate(title: "Sessions", sections: [CPListSection(items: items)])
    interfaceController?.pushTemplate(list, animated: true, completion: nil)
  }
}

extension CarPlayVoiceController: CPInterfaceControllerDelegate {
  func templateDidAppear(_ aTemplate: CPTemplate, animated: Bool) {
    // Coming back from the Sessions list (or any template) resumes the
    // conversation unless one is already running.
    guard isConnected, aTemplate === voiceTemplate, conversation == nil else { return }
    startConversation()
  }
}

import SwiftUI
import UIKit

/// Phone chat screen for one session, shown as the main agent view and picked
/// from the session sidebar, notifications and `ocwatch://session/<id>`. Deep
/// links from the phone's Live Activity hop straight to the OpenCode app
/// instead (see ContentView).
struct PhoneSessionDetailView: View {
  let sessionID: String
  let config: ServerConfig?
  var initial: SessionSnapshot?
  var onOpenSessions: (() -> Void)? = nil

  @State private var snapshot: SessionSnapshot?
  @State private var messages: [TranscriptMessage] = []
  @State private var draft = ""
  @State private var sending = false
  @State private var actionInFlight: String?
  @State private var errorText: String?
  @State private var selections: [String: Set<String>] = [:]
  @State private var textAnswers: [String: String] = [:]
  @State private var boolAnswers: [String: Bool] = [:]
  @State private var openReasoning: Set<String> = []
  @State private var openDetails: Set<String> = []
  @State private var openActivities: [String: Bool] = [:]
  @State private var copiedTurnID: String?
  @State private var copyResetTask: Task<Void, Never>?
  @State private var queued: [QueuedPrompt] = []
  @State private var removingQueued: Set<String> = []
  @State private var isAtBottom = true
  @State private var didInitialScroll = false
  @State private var serverSaysActive = false
  @AppStorage("prompt.delivery") private var promptDeliveryRaw = PromptDelivery.steer.rawValue
  @FocusState private var composerFocused: Bool

  private var api: OpenCodeAPI? { config.map { OpenCodeAPI(config: $0) } }

  private var orderedMessages: [TranscriptMessage] {
    messages
      .filter { $0.type == "user" || $0.type == "assistant" }
      .sorted { lhs, rhs in
        let a = lhs.time?.created ?? 0
        let b = rhs.time?.created ?? 0
        if a != b { return a < b }
        return lhs.id < rhs.id
      }
  }

  var body: some View {
    ScrollViewReader { proxy in
      ZStack(alignment: .bottomTrailing) {
        ScrollView {
          VStack(alignment: .leading, spacing: 24) {
            if let errorText {
              errorBanner(errorText)
            }
            if let snapshot, hasRequests(snapshot) {
              requests(snapshot)
            }
            transcript
            if snapshot?.state == .working {
              WorkingRow(startedAt: workingStartedAt)
            }
            Color.clear.frame(height: 1).id("bottom")
          }
          .padding(.horizontal, OWSpace.xl)
          .padding(.top, OWSpace.lg)
          .padding(.bottom, 32)
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Bool.self) { geometry in
          guard geometry.contentSize.height > 0 else { return true }
          let visibleBottom = geometry.contentOffset.y + geometry.containerSize.height
          return visibleBottom >= geometry.contentSize.height - 140
        } action: { _, atBottom in
          isAtBottom = atBottom
        }
        .onChange(of: transcriptSignature) { _, _ in
          if !didInitialScroll && !orderedMessages.isEmpty {
            didInitialScroll = true
            for delay in [0.0, 0.15, 0.35] {
              DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                proxy.scrollTo("bottom", anchor: .bottom)
                isAtBottom = true
              }
            }
            return
          }
          guard isAtBottom else { return }
          scrollToBottom(proxy, animated: true)
        }
        .onChange(of: snapshot?.state) { _, _ in
          guard isAtBottom else { return }
          scrollToBottom(proxy, animated: true)
        }
        .onAppear {
          if let initial { snapshot = initial }
          DispatchQueue.main.async {
            proxy.scrollTo("bottom", anchor: .bottom)
          }
        }

        if !isAtBottom && !orderedMessages.isEmpty {
          jumpButton(proxy)
        }
      }
    }
    .background(Color(uiColor: .systemBackground).ignoresSafeArea())
    .safeAreaInset(edge: .bottom, spacing: 0) { composerArea }
    .navigationTitle(snapshot?.title ?? "Session")
    .navigationBarTitleDisplayMode(.inline)
    .modifier(ChatNavigationSubtitle(subtitle: navigationSubtitle))
    .toolbar(.visible, for: .navigationBar)
    .toolbar { toolbarContent }
    .task(id: sessionID) { await pollMessages() }
    .task(id: sessionID) { await pollAttention() }
    .preferredColorScheme(.dark)
    .tint(OCPhone.accent)
    .sensoryFeedback(.selection, trigger: promptDeliveryRaw)
  }

  @ToolbarContentBuilder
  private var toolbarContent: some ToolbarContent {
    if let onOpenSessions {
      ToolbarItem(placement: .topBarLeading) {
        SidebarMenuButton(action: onOpenSessions)
      }
    }
    ToolbarItemGroup(placement: .topBarTrailing) {
      if snapshot?.state == .working {
        Button {
          Task { await stop() }
        } label: {
          Label("Stop", systemImage: "stop.fill")
        }
        .tint(OCPhone.danger)
        .disabled(actionInFlight != nil)
        .opacity(actionInFlight == "stop" ? 0.5 : 1)
        .accessibilityLabel("Stop run")
      }
      Button {
        openInOpenCode()
      } label: {
        Label("Open in OpenCode", systemImage: "arrow.up.right.square")
      }
      .accessibilityLabel("Open in OpenCode")
    }
  }

  private func jumpButton(_ proxy: ScrollViewProxy) -> some View {
    Button {
      scrollToBottom(proxy, animated: true)
    } label: {
      Image(systemName: "arrow.down")
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(.primary)
        .frame(width: 44, height: 44)
        .chatGlass(in: Circle(), interactive: true)
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    }
    .buttonStyle(ChatPressButtonStyle())
    .padding(.trailing, OWSpace.lg)
    .padding(.bottom, OWSpace.md)
    .accessibilityLabel("Jump to latest")
    .transition(.opacity.combined(with: .scale(scale: 0.9)))
  }

  private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool) {
    if animated {
      withAnimation(.easeOut(duration: 0.2)) {
        proxy.scrollTo("bottom", anchor: .bottom)
      }
    } else {
      proxy.scrollTo("bottom", anchor: .bottom)
    }
    isAtBottom = true
  }

  // MARK: Header

  private var navigationSubtitle: String {
    if let meta = headerMeta {
      return "\(stateLabel) · \(meta)"
    }
    return stateLabel
  }

  private var stateLabel: String {
    guard let snapshot else { return "Loading…" }
    return snapshot.state.label
  }

  /// Keep the header to one quiet metadata item: the agent when known, else
  /// a short model name. Long provider/model strings truncate badly up here.
  private var headerMeta: String? {
    if let agent = snapshot?.session.agent, !agent.isEmpty { return agent }
    guard let model = snapshot?.session.model?.id?.split(separator: "/").last, !model.isEmpty else {
      return nil
    }
    return String(model)
  }

  private func openInOpenCode() {
    let target = SessionDeepLink.openCode(sessionID: sessionID)
    UIApplication.shared.open(target, options: [:]) { success in
      guard !success else { return }
      Task { @MainActor in
        errorText = "The OpenCode app isn’t installed on this phone."
      }
    }
  }

  private func errorBanner(_ text: String) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: "exclamationmark.triangle.fill")
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(OCPhone.danger)
        .padding(.top, 2)
      Text(text)
        .font(.subheadline)
        .foregroundStyle(OCPhone.danger)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .padding(OWSpace.lg)
    .chatMaterial(in: RoundedRectangle(cornerRadius: OWRadius.lg, style: .continuous))
  }

  // MARK: Composer

  private var showsDeliveryChoice: Bool {
    snapshot?.state == .working || snapshot?.state == .needsYou
  }

  private var promptDelivery: PromptDelivery {
    PromptDelivery(rawValue: promptDeliveryRaw) ?? .steer
  }

  private var promptDeliveryBinding: Binding<PromptDelivery> {
    Binding(
      get: { promptDelivery },
      set: { chosen in
        promptDeliveryRaw = chosen.rawValue
        // Long-press → pick Steer or Queue sends straight away with that
        // method. Selecting is the whole gesture; no second tap on the button.
        guard canSend else { return }
        Task { await send(deliveryOverride: chosen) }
      }
    )
  }

  private var composerArea: some View {
    composer
      .padding(.top, OWSpace.sm)
      .padding(.bottom, OWSpace.sm)
  }

  private var composer: some View {
    // Bottom-aligned like Messages: as the field grows to several lines the
    // send button stays at the bottom, within thumb reach.
    HStack(alignment: .bottom, spacing: 4) {
      TextField("Message", text: $draft, axis: .vertical)
        .lineLimit(1...5)
        .font(.body)
        .foregroundStyle(.primary)
        .focused($composerFocused)
        .padding(.leading, 18)
        .padding(.trailing, 2)
        .padding(.vertical, 14)
        .disabled(config == nil)

      sendButtonWithMenu
        .padding(.trailing, 3)
    }
    .chatGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    .padding(.horizontal, OWSpace.xl)
  }

  @ViewBuilder
  private var sendButtonWithMenu: some View {
    if showsDeliveryChoice {
      sendButton
        .contextMenu {
          Picker("Delivery", selection: promptDeliveryBinding) {
            ForEach(PromptDelivery.allCases, id: \.self) { mode in
              Text(mode.label).tag(mode)
            }
          }
        }
    } else {
      sendButton
    }
  }

  private var sendButton: some View {
    Button {
      guard canSend else { return }
      Task { await send() }
    } label: {
      Group {
        if sending {
          ProgressView()
            .controlSize(.small)
            .tint(.black)
        } else {
          Image(systemName: "arrow.up")
            .font(.system(size: 16, weight: .bold))
        }
      }
      .foregroundStyle(sendButtonActive ? Color.black : Color.secondary)
      .frame(width: 36, height: 36)
      .background {
        Circle().fill(sendButtonActive ? OCPhone.accent : Color.primary.opacity(0.10))
      }
      .frame(width: 44, height: 44)
      .contentShape(Circle())
    }
    .buttonStyle(ChatPressButtonStyle())
    .accessibilityLabel("Send prompt")
    .accessibilityValue(showsDeliveryChoice ? promptDelivery.label : "")
    .accessibilityHint(showsDeliveryChoice ? "Long press to choose Steer or Queue" : "")
  }

  private var sendButtonActive: Bool {
    canSend || sending
  }

  private var canSend: Bool {
    config != nil && !sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  // MARK: Transcript

  @ViewBuilder
  private var transcript: some View {
    let items = conversationItems
    if items.isEmpty && queued.isEmpty {
      if let preview = snapshot?.preview, !preview.isEmpty {
        PhoneMarkdownView(text: preview)
      } else if snapshot == nil {
        HStack(spacing: OWSpace.sm) {
          ProgressView().controlSize(.small)
          Text("Loading conversation…")
            .font(OCPhone.body(13))
            .foregroundStyle(OCPhone.weak)
        }
      } else {
        emptyConversation
      }
    } else {
      VStack(alignment: .leading, spacing: 26) {
        ForEach(items) { item in
          conversationView(item)
        }
        if !queued.isEmpty {
          queuedPromptsView
        }
      }
    }
  }

  // MARK: Queued prompts

  /// Prompts accepted by the server but not yet handed to the agent: they sit
  /// in the session inbox, not in the transcript. Shown under the last message
  /// as pending user bubbles until they are delivered (or removed).
  private var queuedPromptsView: some View {
    VStack(alignment: .leading, spacing: OWSpace.sm) {
      HStack(spacing: OWSpace.xs) {
        Image(systemName: "clock")
          .font(.system(size: 10, weight: .semibold))
          .foregroundStyle(OCPhone.accent)
        Text("QUEUED")
          .font(OCPhone.mono(11))
          .tracking(1.4)
          .foregroundStyle(OCPhone.accent)
        if queued.count > 1 {
          Text("\(queued.count)")
            .font(OCPhone.mono(11, weight: .medium))
            .foregroundStyle(OCPhone.dim)
        }
        Spacer(minLength: 0)
      }
      ForEach(queued) { prompt in
        queuedRow(prompt)
      }
    }
    .id("queued")
    .accessibilityElement(children: .contain)
  }

  private func queuedRow(_ prompt: QueuedPrompt) -> some View {
    let removing = removingQueued.contains(prompt.id)
    return HStack(alignment: .top) {
      Spacer(minLength: 52)
      VStack(alignment: .trailing, spacing: OWSpace.xs) {
        Text(PhoneInlineMarkdown.attributed(prompt.prompt, size: 16, color: OCPhone.text.opacity(0.88)))
          .lineSpacing(4)
          .textSelection(.enabled)
          .padding(.horizontal, OWSpace.lg)
          .padding(.vertical, OWSpace.md)
          .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
              .fill(OCPhone.userBubble.opacity(0.5))
              .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                  .strokeBorder(OCPhone.accent.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
              )
          )
          .opacity(removing ? 0.4 : 1)
        HStack(spacing: OWSpace.sm) {
          Text(prompt.delivery == "steer" ? "Steer · joins this run" : "Queued · waits for this run to end")
            .font(OCPhone.body(11, weight: .medium))
            .foregroundStyle(OCPhone.dim)
          Button {
            Task { await removeQueued(prompt) }
          } label: {
            Image(systemName: removing ? "ellipsis" : "xmark.circle")
              .font(.system(size: 13, weight: .medium))
              .foregroundStyle(OCPhone.weak)
              .frame(width: 28, height: 28)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .disabled(removing)
          .accessibilityLabel("Remove queued message")
        }
      }
    }
  }

  private func removeQueued(_ prompt: QueuedPrompt) async {
    guard let api, !removingQueued.contains(prompt.id) else { return }
    removingQueued.insert(prompt.id)
    defer { removingQueued.remove(prompt.id) }
    do {
      try await api.removeQueuedPrompt(sessionID: sessionID, inboxID: prompt.id)
      queued.removeAll { $0.id == prompt.id }
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
    } catch {
      errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
  }

  private var emptyConversation: some View {
    VStack(spacing: OWSpace.md) {
      Image(systemName: "bubble.left.and.bubble.right")
        .font(.system(size: 28, weight: .regular))
        .foregroundStyle(.tertiary)
      Text("No messages yet")
        .font(.headline)
        .foregroundStyle(.primary)
      Text("Send a prompt below to start the conversation.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 56)
  }

  @ViewBuilder
  private func conversationView(_ item: ConversationItem) -> some View {
    switch item {
    case let .user(_, text):
      userMessage(text)
    case let .assistant(id, blocks):
      assistantTurn(id: id, blocks: blocks)
    }
  }

  @ViewBuilder
  private func userMessage(_ text: String) -> some View {
    HStack(alignment: .top) {
      Spacer(minLength: 52)
      Text(PhoneInlineMarkdown.attributed(text, size: 16, color: OCPhone.text))
        .lineSpacing(4)
        .textSelection(.enabled)
        .padding(.horizontal, OWSpace.lg)
        .padding(.vertical, OWSpace.md)
        .background(
          RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(OCPhone.userBubble)
        )
        .contextMenu {
          Button {
            UIPasteboard.general.string = text
          } label: {
            Label("Copy", systemImage: "doc.on.doc")
          }
        }
    }
  }

  @ViewBuilder
  private func assistantTurn(id: String, blocks: [AssistantBlockItem]) -> some View {
    VStack(alignment: .leading, spacing: OWSpace.xs) {
      VStack(alignment: .leading, spacing: 14) {
        ForEach(blocks) { block in
          switch block {
          case let .prose(_, text):
            PhoneMarkdownView(text: text)
          case let .activity(id, steps):
            ActivityGroupRow(
              groupID: id,
              steps: steps,
              isLive: snapshot?.state == .working,
              openGroups: $openActivities,
              openReasoning: $openReasoning,
              openDetails: $openDetails
            )
          }
        }
      }
      if let response = responseText(from: blocks) {
        copyButton(turnID: id, text: response)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// The prose of one assistant turn — what "copy response" copies. Reasoning
  /// and tool rows stay behind.
  private func responseText(from blocks: [AssistantBlockItem]) -> String? {
    let text = blocks.compactMap { block -> String? in
      guard case let .prose(_, text) = block else { return nil }
      let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.isEmpty ? nil : trimmed
    }.joined(separator: "\n\n")
    return text.isEmpty ? nil : text
  }

  /// A small glyph tucked under the response; tapping copies the whole reply
  /// and briefly turns into a checkmark.
  private func copyButton(turnID: String, text: String) -> some View {
    let copied = copiedTurnID == turnID
    return Button {
      UIPasteboard.general.string = text
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
      copiedTurnID = turnID
      copyResetTask?.cancel()
      copyResetTask = Task { @MainActor in
        try? await Task.sleep(for: .seconds(1.6))
        guard !Task.isCancelled else { return }
        if copiedTurnID == turnID { copiedTurnID = nil }
      }
    } label: {
      Image(systemName: copied ? "checkmark" : "doc.on.doc")
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(copied ? OWColor.success : OWColor.textTertiary)
        .frame(width: 32, height: 28, alignment: .leading)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(copied ? "Copied" : "Copy response")
    .animation(.easeInOut(duration: 0.15), value: copied)
  }

  private var conversationItems: [ConversationItem] {
    Self.buildConversation(orderedMessages)
  }

  /// Consecutive assistant messages are one turn (OpenCode emits a message per
  /// step). Merge them, then fold each run of reasoning/tool blocks into one
  /// compact activity row so the chat reads as prose, not a debug log.
  private static func buildConversation(_ messages: [TranscriptMessage]) -> [ConversationItem] {
    var items: [ConversationItem] = []
    var pending: [TranscriptMessage] = []

    func flushTurn() {
      guard let first = pending.first else { return }
      let turnID = first.id
      var blocks: [AssistantBlockItem] = []
      var steps: [ActivityStep] = []
      var stepStart = 0

      func flushActivity() {
        guard !steps.isEmpty else { return }
        blocks.append(.activity(id: "\(turnID)-activity-\(stepStart)", steps: steps))
        steps = []
      }

      for message in pending {
        let content = message.content ?? []
        if content.isEmpty {
          let prose = message.plainText
          if !prose.isEmpty {
            flushActivity()
            blocks.append(.prose(id: "\(message.id)-prose", text: prose))
          }
          continue
        }
        for (index, block) in content.enumerated() {
          switch block.type {
          case "reasoning":
            let text = (block.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if steps.isEmpty { stepStart = blocks.count }
            let milliseconds = PhoneFormat.milliseconds(from: block.time?.created, to: block.time?.completed)
            steps.append(.reasoning(
              id: "\(message.id)-reason-\(index)",
              text: text,
              duration: milliseconds.map { PhoneFormat.duration(milliseconds: $0) },
              durationMs: milliseconds
            ))
          case "tool":
            if steps.isEmpty { stepStart = blocks.count }
            let id = block.id ?? "\(message.id)-tool-\(index)"
            steps.append(.tool(id: id, info: PhoneToolInfo(block: block)))
          case "text":
            let text = (block.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            flushActivity()
            blocks.append(.prose(id: "\(message.id)-text-\(index)", text: block.text ?? text))
          default:
            break
          }
        }
      }
      flushActivity()
      if !blocks.isEmpty {
        items.append(.assistant(id: turnID, blocks: blocks))
      }
      pending = []
    }

    for message in messages {
      if message.type == "user" {
        flushTurn()
        let text = message.plainText
        if !text.isEmpty {
          items.append(.user(id: message.id, text: text))
        }
      } else if message.type == "assistant" {
        pending.append(message)
      }
    }
    flushTurn()
    return items
  }

  private var workingStartedAt: Date? {
    if let time = snapshot?.session.time,
       let busy = time.busy, busy > 0,
       busy > (time.idle ?? 0) {
      return Date(timeIntervalSince1970: busy / 1000)
    }
    return orderedMessages.last?.createdAt
  }

  private var transcriptSignature: String {
    var parts: [String] = ["\(snapshot?.state.rawValue ?? ""):\(snapshot?.permissions.count ?? 0):\(snapshot?.forms.count ?? 0)"]
    for message in orderedMessages {
      parts.append("\(message.id):\(message.plainText.count):\(message.content?.count ?? 0)")
      for block in message.content ?? [] {
        parts.append("\(block.type):\(block.text?.count ?? 0):\(block.state?.status ?? ""):\(block.state?.content?.first?.text?.count ?? 0)")
      }
    }
    for prompt in queued {
      parts.append("queued:\(prompt.id):\(prompt.prompt.count)")
    }
    return parts.joined(separator: "|")
  }

  private func toggleReasoning(_ id: String) {
    if openReasoning.contains(id) { openReasoning.remove(id) } else { openReasoning.insert(id) }
  }

  private func toggleDetail(_ id: String) {
    if openDetails.contains(id) { openDetails.remove(id) } else { openDetails.insert(id) }
  }

  // MARK: Requests

  private func hasRequests(_ snapshot: SessionSnapshot) -> Bool {
    !snapshot.permissions.isEmpty || !snapshot.forms.isEmpty
  }

  @ViewBuilder
  private func requests(_ snapshot: SessionSnapshot) -> some View {
    VStack(alignment: .leading, spacing: OWSpace.lg) {
      ForEach(snapshot.permissions) { permission in
        permissionCard(permission)
      }
      ForEach(snapshot.forms) { form in
        formCard(form, directory: snapshot.session.directory)
      }
    }
  }

  private func permissionCard(_ permission: PermissionRequest) -> some View {
    VStack(alignment: .leading, spacing: OWSpace.lg) {
      HStack(spacing: OWSpace.sm) {
        Image(systemName: "hand.raised.fill")
          .font(.system(size: 12, weight: .semibold))
        Text("PERMISSION")
          .font(.caption2.weight(.semibold))
          .tracking(0.8)
        Spacer()
        if actionInFlight == permission.id {
          ProgressView().controlSize(.small).tint(OCPhone.accent)
        }
      }
      .foregroundStyle(OCPhone.accent)

      Text(permission.summary)
        .font(.body.weight(.semibold))
        .foregroundStyle(.primary)
        .fixedSize(horizontal: false, vertical: true)

      HStack(spacing: OWSpace.sm) {
        permissionButton("Allow once", decision: "once", permission: permission, prominent: true)
        permissionButton("Always", decision: "always", permission: permission)
        permissionButton("Reject", decision: "reject", permission: permission, destructive: true)
      }
    }
    .chatCard()
  }

  private func permissionButton(
    _ title: String,
    decision: String,
    permission: PermissionRequest,
    prominent: Bool = false,
    destructive: Bool = false
  ) -> some View {
    Button {
      Task { await reply(permission: permission, decision: decision) }
    } label: {
      Text(title)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .buttonStyle(ChatGlassButtonStyle(prominent: prominent, destructive: destructive))
    .disabled(actionInFlight != nil)
  }

  private func formCard(_ form: FormRequest, directory: String) -> some View {
    VStack(alignment: .leading, spacing: OWSpace.lg) {
      HStack(spacing: OWSpace.sm) {
        Image(systemName: "questionmark.bubble.fill")
          .font(.system(size: 12, weight: .semibold))
        Text("QUESTION")
          .font(.caption2.weight(.semibold))
          .tracking(0.8)
        Spacer()
        if actionInFlight == form.id {
          ProgressView().controlSize(.small).tint(OCPhone.accent)
        }
      }
      .foregroundStyle(OCPhone.accent)

      Text(form.title)
        .font(.body.weight(.semibold))
        .foregroundStyle(.primary)
        .fixedSize(horizontal: false, vertical: true)

      ForEach(form.fields ?? []) { field in
        formField(field)
      }

      Button {
        Task { await answer(form, directory: directory) }
      } label: {
        HStack(spacing: OWSpace.sm) {
          if actionInFlight == form.id {
            ProgressView().controlSize(.small).tint(.black)
          }
          Text("Send answer")
        }
        .lineLimit(1)
      }
      .buttonStyle(ChatGlassButtonStyle(prominent: true))
      .disabled(actionInFlight != nil || !isComplete(form))
    }
    .chatCard()
  }

  @ViewBuilder
  private func formField(_ field: FormField) -> some View {
    VStack(alignment: .leading, spacing: OWSpace.sm) {
      if let title = field.title, !title.isEmpty {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
      }
      if let description = field.description, !description.isEmpty {
        Text(description).font(.footnote).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      if let options = field.choiceOptions, !options.isEmpty {
        VStack(spacing: 0) {
          ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
            Button {
              toggle(option, field: field)
            } label: {
              HStack(spacing: OWSpace.md) {
                Image(systemName: selectionIcon(option, field: field))
                  .font(.system(size: 19, weight: .regular))
                  .foregroundStyle(isSelected(option, field: field) ? OCPhone.accent : Color.secondary)
                  .frame(width: 24)
                Text(option.label)
                  .font(.body)
                  .foregroundStyle(.primary)
                  .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
              }
              .padding(.horizontal, OWSpace.lg)
              .frame(minHeight: 50)
              .contentShape(Rectangle())
            }
            .buttonStyle(ChatPressButtonStyle())
            if index < options.count - 1 {
              Divider()
                .padding(.leading, 52)
            }
          }
        }
        .chatMaterial(in: RoundedRectangle(cornerRadius: OWRadius.lg, style: .continuous))
      } else if field.type == "boolean" {
        HStack(spacing: OWSpace.sm) {
          boolButton("Yes", value: true, field: field)
          boolButton("No", value: false, field: field)
        }
      } else {
        TextField("Answer", text: Binding(
          get: { textAnswers[field.key] ?? "" },
          set: { textAnswers[field.key] = $0 }
        ))
        .font(.body)
        .foregroundStyle(.primary)
        .padding(.horizontal, OWSpace.lg)
        .padding(.vertical, 13)
        .frame(minHeight: 50)
        .background(
          RoundedRectangle(cornerRadius: OWRadius.lg, style: .continuous)
            .fill(Color.primary.opacity(0.06))
        )
        .overlay(
          RoundedRectangle(cornerRadius: OWRadius.lg, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
      }
    }
  }

  private func boolButton(_ title: String, value: Bool, field: FormField) -> some View {
    let selected = boolAnswers[field.key] == value
    return Button {
      boolAnswers[field.key] = value
    } label: {
      Text(title)
    }
    .buttonStyle(ChatGlassButtonStyle(prominent: selected))
  }

  private func isSelected(_ option: FormOption, field: FormField) -> Bool {
    selections[field.key]?.contains(option.value) ?? false
  }

  private func selectionIcon(_ option: FormOption, field: FormField) -> String {
    let selected = isSelected(option, field: field)
    if field.type == "multiselect" { return selected ? "checkmark.square.fill" : "square" }
    return selected ? "largecircle.fill.circle" : "circle"
  }

  private func toggle(_ option: FormOption, field: FormField) {
    var chosen = selections[field.key] ?? []
    if field.type == "multiselect" {
      if chosen.contains(option.value) { chosen.remove(option.value) } else { chosen.insert(option.value) }
    } else {
      chosen = [option.value]
    }
    selections[field.key] = chosen
  }

  private func isComplete(_ form: FormRequest) -> Bool {
    for field in form.fields ?? [] where field.required == true {
      if field.type == "multiselect" {
        if (selections[field.key] ?? []).isEmpty { return false }
      } else if field.type == "boolean" {
        if boolAnswers[field.key] == nil { return false }
      } else if let options = field.choiceOptions, !options.isEmpty {
        if (selections[field.key] ?? []).isEmpty { return false }
      } else if (textAnswers[field.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return false
      }
    }
    return true
  }

  private func answers(for form: FormRequest) -> [String: FormAnswer] {
    var payload: [String: FormAnswer] = [:]
    for field in form.fields ?? [] {
      if field.type == "multiselect" {
        let values = Array(selections[field.key] ?? [])
        if !values.isEmpty { payload[field.key] = .strings(values) }
      } else if field.type == "boolean" {
        if let value = boolAnswers[field.key] { payload[field.key] = .boolean(value) }
      } else if let options = field.choiceOptions, !options.isEmpty {
        if let value = options.first(where: { isSelected($0, field: field) })?.value {
          payload[field.key] = .string(value)
        }
      } else if let text = textAnswers[field.key]?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
        payload[field.key] = .string(text)
      }
    }
    return payload
  }

  // MARK: Actions

  private func reply(permission: PermissionRequest, decision: String) async {
    guard let api, actionInFlight == nil else { return }
    actionInFlight = permission.id
    errorText = nil
    defer { actionInFlight = nil }
    do {
      try await api.reply(permission: permission, decision: decision)
      await refreshAttention()
      await refreshMessages()
    } catch {
      errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
  }

  private func answer(_ form: FormRequest, directory: String) async {
    guard let api, actionInFlight == nil else { return }
    actionInFlight = form.id
    errorText = nil
    defer { actionInFlight = nil }
    do {
      try await api.answer(form: form, answers: answers(for: form), directory: directory)
      selections = [:]
      textAnswers = [:]
      boolAnswers = [:]
      await refreshAttention()
      await refreshMessages()
    } catch {
      errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
  }

  private func stop() async {
    guard let api, actionInFlight == nil else { return }
    actionInFlight = "stop"
    errorText = nil
    defer { actionInFlight = nil }
    do {
      try await api.interrupt(sessionID: sessionID)
      await refreshMessages()
      await refreshAttention()
    } catch {
      errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
  }

  private func send(deliveryOverride: PromptDelivery? = nil) async {
    guard let api else { return }
    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, !sending else { return }
    sending = true
    errorText = nil
    draft = ""
    defer { sending = false }
    do {
      let delivery: PromptDelivery = deliveryOverride ?? (showsDeliveryChoice ? promptDelivery : .steer)
      _ = try await api.prompt(sessionID: sessionID, text: text, delivery: delivery)
      await refreshMessages()
    } catch {
      // A request can fail after the server already accepted the prompt — a
      // timeout on the way back is the usual one over a tunnel. Restoring the
      // draft then leaves the sent text sitting in the field as if it never
      // went. Ask the server whether the message landed before putting it back.
      let landed = await promptAccepted(api: api, text: text)
      if !landed {
        draft = text
        errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
      }
      await refreshMessages()
    }
  }

  /// True when a user message with this text has just arrived on the server.
  private func promptAccepted(api: OpenCodeAPI, text: String) async -> Bool {
    let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let freshAfter = Date().addingTimeInterval(-180).timeIntervalSince1970 * 1000
    for attempt in 0..<3 {
      if let latest = try? await api.messages(sessionID: sessionID, limit: 10),
         latest.contains(where: { message in
           message.type == "user"
             && message.plainText.trimmingCharacters(in: .whitespacesAndNewlines) == wanted
             && (message.time?.created ?? 0) >= freshAfter
         }) {
        return true
      }
      if attempt < 2 { try? await Task.sleep(for: .milliseconds(400)) }
    }
    return false
  }

  // MARK: Polling

  private func pollMessages() async {
    if snapshot == nil, let initial { snapshot = initial }
    await refreshMessages()
    while !Task.isCancelled {
      let seconds: Double = snapshot?.state == .working ? 2 : 5
      try? await Task.sleep(for: .seconds(seconds))
      guard !Task.isCancelled else { return }
      await refreshMessages()
    }
  }

  private func pollAttention() async {
    if snapshot == nil, let initial { snapshot = initial }
    await refreshAttention()
    while !Task.isCancelled {
      try? await Task.sleep(for: .seconds(5))
      guard !Task.isCancelled else { return }
      await refreshAttention()
    }
  }

  private func refreshMessages() async {
    guard let api else { return }
    async let latestTask = try? await api.session(id: sessionID)
    async let messagesTask = try? await api.messages(sessionID: sessionID, limit: 40)
    async let activeTask = try? await api.active()
    async let inboxTask = try? await api.inbox(sessionID: sessionID)
    let latest = await latestTask
    let fetched = await messagesTask
    let active = await activeTask ?? []
    if let items = await inboxTask {
      queued = items.filter { $0.isUser && !$0.prompt.isEmpty }
    }
    if let fetched { messages = fetched }
    guard let latest else { return }
    let current = snapshot
    let permissions = current?.permissions ?? []
    let forms = current?.forms ?? []
    let running = active.contains(sessionID) || latest.isRunning
    serverSaysActive = running
    let state = runState(
      session: latest,
      hasAttention: !permissions.isEmpty || !forms.isEmpty,
      isRunning: running
    )
    snapshot = SessionSnapshot(
      session: latest,
      state: state,
      preview: current?.preview,
      userPreview: current?.userPreview,
      permissions: permissions,
      forms: forms
    )
  }

  private func refreshAttention() async {
    guard let api else { return }
    let directory = snapshot?.session.directory ?? initial?.session.directory ?? ""
    guard !directory.isEmpty else { return }
    async let permissionsTask = try? await api.permissions(directory: directory)
    async let formsTask = try? await api.forms(directory: directory)
    let fetchedPermissions = (await permissionsTask ?? []).filter { $0.sessionID == sessionID }
    let fetchedForms = (await formsTask ?? []).filter { $0.sessionID == sessionID || $0.isGlobal }
    guard let current = snapshot else { return }
    let state = runState(
      session: current.session,
      hasAttention: !fetchedPermissions.isEmpty || !fetchedForms.isEmpty,
      isRunning: serverSaysActive || current.session.isRunning || current.state == .working
    )
    guard fetchedPermissions != current.permissions || fetchedForms != current.forms || state != current.state else {
      return
    }
    snapshot = SessionSnapshot(
      session: current.session,
      state: state,
      preview: current.preview,
      userPreview: current.userPreview,
      permissions: fetchedPermissions,
      forms: fetchedForms
    )
  }

  private func runState(session: SessionSummary, hasAttention: Bool, isRunning: Bool) -> RunState {
    if hasAttention { return .needsYou }
    if isRunning { return .working }
    if session.outcome == "interrupted" { return .interrupted }
    if session.outcome == "failed" || session.outcome == "error" { return .failed }
    return .idle
  }
}

// MARK: - Transcript rows

private enum ConversationItem: Identifiable {
  case user(id: String, text: String)
  case assistant(id: String, blocks: [AssistantBlockItem])

  var id: String {
    switch self {
    case let .user(id, _): id
    case let .assistant(id, _): id
    }
  }
}

private enum AssistantBlockItem: Identifiable {
  case prose(id: String, text: String)
  case activity(id: String, steps: [ActivityStep])

  var id: String {
    switch self {
    case let .prose(id, _): id
    case let .activity(id, _): id
    }
  }
}

private enum ActivityStep: Identifiable {
  case reasoning(id: String, text: String, duration: String?, durationMs: Double?)
  case tool(id: String, info: PhoneToolInfo)

  var id: String {
    switch self {
    case let .reasoning(id, _, _, _): id
    case let .tool(id, _): id
    }
  }

  var isRunning: Bool {
    if case let .tool(_, info) = self { return info.isRunning }
    return false
  }

  var durationMs: Double? {
    switch self {
    case let .reasoning(_, _, _, durationMs): durationMs
    case let .tool(_, info): info.durationMs
    }
  }
}

/// One quiet summary row for a run of thoughts and tool calls. Collapsed once
/// finished; automatically open while a step is still running, so live work
/// stays visible without turning a finished turn into a wall of log lines.
private struct ActivityGroupRow: View {
  let groupID: String
  let steps: [ActivityStep]
  let isLive: Bool
  @Binding var openGroups: [String: Bool]
  @Binding var openReasoning: Set<String>
  @Binding var openDetails: Set<String>

  private var tools: [PhoneToolInfo] {
    steps.compactMap { step in
      if case let .tool(_, info) = step { return info }
      return nil
    }
  }

  private var reasoningCount: Int {
    steps.filter { if case .reasoning = $0 { return true } else { return false } }.count
  }

  private var runningTool: PhoneToolInfo? {
    guard isLive else { return nil }
    return tools.last { $0.isRunning }
  }

  private var isRunning: Bool { runningTool != nil }
  private var failedCount: Int { tools.filter(\.isFailed).count }
  private var totalMs: Double {
    steps.compactMap { $0.durationMs }.reduce(0, +)
  }
  // Collapsed by default — even while running, the summary names the live
  // step. Tapping opens the full step list; finished turns stay out of the way.
  private var isOpen: Bool { openGroups[groupID] ?? false }

  private var title: String {
    if isRunning { return "Working" }
    if !tools.isEmpty {
      if totalMs > 0 { return "Worked for \(PhoneFormat.duration(milliseconds: totalMs))" }
      return "Worked"
    }
    if let ms = steps.compactMap({ $0.durationMs }).first, ms > 0 {
      return "Thought for \(PhoneFormat.duration(milliseconds: ms))"
    }
    return "Thought"
  }

  private var detail: String? {
    if let running = runningTool {
      return running.target.isEmpty ? running.label : "\(running.label) \(running.target)"
    }
    var parts: [String] = []
    if !tools.isEmpty {
      parts.append("\(tools.count) tool\(tools.count == 1 ? "" : "s")")
      if reasoningCount > 0 {
        parts.append("\(reasoningCount) thought\(reasoningCount == 1 ? "" : "s")")
      }
    }
    if failedCount > 0 {
      parts.append("\(failedCount) failed")
    }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  private var leadingIcon: String {
    if failedCount > 0 { return "exclamationmark.triangle" }
    return tools.isEmpty ? "sparkles" : "wrench.and.screwdriver"
  }

  private var detailColor: Color {
    if failedCount > 0 && !isRunning { return OCPhone.danger }
    return .secondary
  }

  var body: some View {
    VStack(alignment: .leading, spacing: OWSpace.sm) {
      Button {
        withAnimation(.snappy(duration: 0.24)) {
          openGroups[groupID] = !isOpen
        }
      } label: {
        HStack(spacing: OWSpace.md) {
          Group {
            if isRunning {
              ProgressView()
                .controlSize(.small)
                .tint(OCPhone.accent)
            } else {
              Image(systemName: leadingIcon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(failedCount > 0 ? OCPhone.danger : Color.secondary)
            }
          }
          .frame(width: 24)

          VStack(alignment: .leading, spacing: 2) {
            Text(title)
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(failedCount > 0 && !isRunning ? OCPhone.danger : Color.primary)
              .lineLimit(1)
            if let detail {
              Text(detail)
                .font(.caption)
                .foregroundStyle(detailColor)
                .lineLimit(1)
            }
          }

          Spacer(minLength: OWSpace.sm)
          Image(systemName: isOpen ? "chevron.up" : "chevron.down")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.tertiary)
            .frame(width: 20)
        }
        .padding(.horizontal, OWSpace.lg)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
      }
      .buttonStyle(ChatPressButtonStyle())
      .chatGlass(in: RoundedRectangle(cornerRadius: 27, style: .continuous), interactive: true)

      if isOpen {
        VStack(spacing: 0) {
          ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
            if index > 0 {
              Divider().padding(.leading, 48)
            }
            switch step {
            case let .reasoning(id, text, duration, _):
              ReasoningRow(
                text: text,
                duration: duration,
                isOpen: openReasoning.contains(id),
                toggle: {
                  withAnimation(.snappy(duration: 0.22)) {
                    if openReasoning.contains(id) {
                      openReasoning.remove(id)
                    } else {
                      openReasoning.insert(id)
                    }
                  }
                }
              )
            case let .tool(id, info):
              ToolStepRow(
                info: info,
                isOpen: openDetails.contains(id),
                toggleDetail: {
                  withAnimation(.snappy(duration: 0.22)) {
                    if openDetails.contains(id) {
                      openDetails.remove(id)
                    } else {
                      openDetails.insert(id)
                    }
                  }
                }
              )
            }
          }
        }
        .padding(.vertical, OWSpace.xs)
        .chatMaterial(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .transition(.opacity.combined(with: .move(edge: .top)))
      }
    }
  }
}

private struct ReasoningRow: View {
  let text: String
  let duration: String?
  let isOpen: Bool
  let toggle: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Button(action: toggle) {
        HStack(spacing: OWSpace.md) {
          Image(systemName: "sparkles")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 24)
          Text(duration.map { "Thought for \($0)" } ?? "Thinking")
            .font(.subheadline)
            .foregroundStyle(.secondary)
          Spacer(minLength: 0)
          Image(systemName: isOpen ? "chevron.up" : "chevron.down")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.tertiary)
            .frame(width: 20)
        }
        .padding(.horizontal, OWSpace.md)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(ChatPressButtonStyle())

      if isOpen {
        Text(text)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .lineSpacing(4)
          .textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.leading, 48)
          .padding(.trailing, OWSpace.lg)
          .padding(.bottom, OWSpace.md)
      }
    }
  }
}

private struct ToolStepRow: View {
  let info: PhoneToolInfo
  let isOpen: Bool
  let toggleDetail: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Button(action: toggleDetail) {
        HStack(spacing: OWSpace.md) {
          Image(systemName: info.icon)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 24)
          Text(info.label)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.primary)
          if !info.target.isEmpty {
            Text(info.target)
              .font(.footnote.monospaced())
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
          Spacer(minLength: 4)
          if let duration = info.duration, !info.isRunning {
            Text(duration)
              .font(.caption.monospacedDigit())
              .foregroundStyle(.tertiary)
          }
          statusIcon
          if info.hasDetails {
            Image(systemName: isOpen ? "chevron.up" : "chevron.down")
              .font(.system(size: 11, weight: .semibold))
              .foregroundStyle(.tertiary)
              .frame(width: 20)
          }
        }
        .padding(.horizontal, OWSpace.md)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(ChatPressButtonStyle())
      .disabled(!info.hasDetails)

      if isOpen && info.hasDetails {
        ToolDetailBand(info: info)
          .padding(.leading, 48)
          .padding(.trailing, OWSpace.md)
          .padding(.bottom, OWSpace.md)
      }
    }
  }

  @ViewBuilder
  private var statusIcon: some View {
    if info.isRunning {
      ProgressView()
        .controlSize(.mini)
        .tint(OCPhone.accent)
    } else if info.isFailed {
      Image(systemName: "xmark.circle.fill")
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(OCPhone.danger)
    } else if !info.isCompleted {
      Image(systemName: "circle")
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.tertiary)
    }
  }
}

private struct ToolDetailBand: View {
  let info: PhoneToolInfo

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let title = info.inputTitle, let text = info.inputText, !text.isEmpty {
        section(title: title) {
          ScrollView(.horizontal, showsIndicators: false) {
            Text(text)
              .font(.system(size: 13, weight: .regular, design: .monospaced))
              .foregroundStyle(OCPhone.bodyText)
              .lineSpacing(3)
              .textSelection(.enabled)
              .fixedSize(horizontal: true, vertical: true)
              .padding(OWSpace.md)
          }
        }
      }
      if let patch = info.patchText, !patch.isEmpty {
        if info.inputText != nil && !(info.inputText ?? "").isEmpty {
          Divider()
        }
        section(title: "CHANGES") {
          ScrollView(.horizontal, showsIndicators: false) {
            Text(PhoneDiff.attributed(patch))
              .lineSpacing(3)
              .textSelection(.enabled)
              .fixedSize(horizontal: true, vertical: true)
              .padding(OWSpace.md)
          }
        }
      }
      if let output = info.outputText, !output.isEmpty {
        if (info.inputText ?? "").isEmpty == false || (info.patchText ?? "").isEmpty == false {
          Divider()
        }
        section(title: "OUTPUT") {
          Text(output)
            .font(.system(size: 13, weight: .regular, design: .monospaced))
            .foregroundStyle(OCPhone.bodyText)
            .lineSpacing(3)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(OWSpace.md)
        }
      }
    }
    .background(
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .fill(Color.primary.opacity(0.05))
    )
    .overlay(
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
    )
  }

  @ViewBuilder
  private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title)
        .font(.caption2.weight(.semibold))
        .tracking(0.8)
        .foregroundStyle(.secondary)
        .padding(.horizontal, OWSpace.md)
        .padding(.top, OWSpace.sm)
        .padding(.bottom, OWSpace.xs)
      content()
    }
  }
}

private struct WorkingRow: View {
  let startedAt: Date?

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      HStack(spacing: OWSpace.sm) {
        ProgressView()
          .controlSize(.small)
          .tint(OCPhone.accent)
        Text("Working")
          .font(.subheadline.weight(.medium))
          .foregroundStyle(.primary)
        if let startedAt {
          Text(PhoneFormat.elapsed(from: startedAt, to: context.date))
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
      }
      .padding(.horizontal, OWSpace.xs)
      .padding(.vertical, OWSpace.sm)
    }
  }
}

/// Subtle press feedback for the quiet controls inside the transcript.
struct ChatPressButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .opacity(configuration.isPressed ? 0.62 : 1)
      .scaleEffect(configuration.isPressed ? 0.985 : 1)
      .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }
}

/// Native Liquid Glass on iOS 26; a thin material fallback before that.
extension View {
  @ViewBuilder
  func chatGlass(in shape: some InsettableShape, interactive: Bool = false) -> some View {
    if #available(iOS 26.0, *) {
      self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
    } else {
      self
        .background(.ultraThinMaterial, in: shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
    }
  }

  func chatMaterial(in shape: some InsettableShape) -> some View {
    self
      .background(.ultraThinMaterial, in: shape)
      .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
  }

  func chatCard() -> some View {
    self
      .padding(OWSpace.xl)
      .frame(maxWidth: .infinity, alignment: .leading)
      .chatMaterial(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
  }
}

/// Native navigation subtitle on iOS 26, plain title before it.
private struct ChatNavigationSubtitle: ViewModifier {
  let subtitle: String

  @ViewBuilder
  func body(content: Content) -> some View {
    if #available(iOS 26.0, *) {
      content.navigationSubtitle(Text(subtitle))
    } else {
      content
    }
  }
}

struct ChatGlassButtonStyle: ButtonStyle {
  var prominent = false
  var destructive = false
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(foreground)
      .padding(.horizontal, OWSpace.md)
      .frame(maxWidth: .infinity, minHeight: 46)
      .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      .background { background }
      .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.42)
      .scaleEffect(configuration.isPressed ? 0.985 : 1)
      .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }

  private var foreground: Color {
    if prominent { return .black }
    if destructive { return OCPhone.danger }
    return .primary
  }

  @ViewBuilder
  private var background: some View {
    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
    if prominent {
      shape.fill(OCPhone.accent)
    } else if #available(iOS 26.0, *) {
      Color.clear.glassEffect(
        .regular.tint(destructive ? OCPhone.danger : nil).interactive(),
        in: shape
      )
    } else {
      shape.fill(.ultraThinMaterial)
        .overlay(
          shape.strokeBorder(
            destructive ? OCPhone.danger.opacity(0.5) : Color.primary.opacity(0.12),
            lineWidth: 1
          )
        )
    }
  }
}

@MainActor
private enum PhoneDiff {
  static func attributed(_ patch: String) -> AttributedString {
    let baseFont = Font.system(size: 12, weight: .regular, design: .monospaced)
    var result = AttributedString()
    let lines = patch.components(separatedBy: "\n")
    for (index, line) in lines.enumerated() {
      var part = AttributedString(line)
      part.font = baseFont
      if line.hasPrefix("+++") || line.hasPrefix("---") || line.hasPrefix("Index:") || line.hasPrefix("===") || line.hasPrefix("diff ") {
        part.foregroundColor = OCPhone.dim
      } else if line.hasPrefix("@@") {
        part.foregroundColor = OCPhone.accent
      } else if line.hasPrefix("+") {
        part.foregroundColor = OWColor.success
      } else if line.hasPrefix("-") {
        part.foregroundColor = OWColor.danger
      } else {
        part.foregroundColor = OCPhone.bodyText
      }
      result.append(part)
      if index < lines.count - 1 {
        var newline = AttributedString("\n")
        newline.font = baseFont
        result.append(newline)
      }
    }
    return result
  }
}

// MARK: - Tool formatting

struct PhoneToolInfo {
  let name: String
  let label: String
  let target: String
  let icon: String
  let status: String
  let duration: String?
  let durationMs: Double?
  let inputTitle: String?
  let inputText: String?
  let patchText: String?
  let outputText: String?

  var isRunning: Bool { status.lowercased() == "running" }
  var isFailed: Bool {
    let value = status.lowercased()
    return value == "failed" || value == "error"
  }
  var isCompleted: Bool {
    let value = status.lowercased()
    return value == "completed" || value == "success"
  }
  var hasDetails: Bool {
    !(inputText ?? "").isEmpty || !(patchText ?? "").isEmpty || !(outputText ?? "").isEmpty
  }

  init(block: TranscriptMessage.Block) {
    let name = block.name ?? "tool"
    let lower = name.lowercased()
    let input = block.state?.input
    let path = input?["path"]?.stringValue
      ?? input?["filePath"]?.stringValue
      ?? input?["file"]?.stringValue
      ?? ""
    let shortPath = PhoneToolInfo.shortPath(path)

    var label = name.replacingOccurrences(of: "_", with: " ").capitalized
    var target = ""
    var icon = "wrench.and.screwdriver"

    switch lower {
    case "shell", "bash", "execute":
      label = "Run"
      icon = "terminal"
      let command = input?["command"]?.stringValue
        ?? input?["code"]?.stringValue
        ?? input?.firstString
        ?? ""
      target = PhoneToolInfo.firstLine(command)
    case "read":
      label = "Read"
      icon = "doc.text"
      target = shortPath.isEmpty ? PhoneToolInfo.firstLine(input?.firstString ?? "") : shortPath
    case "edit", "apply_patch":
      label = "Edit"
      icon = "pencil"
      target = shortPath.isEmpty ? PhoneToolInfo.firstLine(input?.firstString ?? "") : shortPath
    case "write":
      label = "Write"
      icon = "square.and.pencil"
      target = shortPath.isEmpty ? PhoneToolInfo.firstLine(input?.firstString ?? "") : shortPath
    case "webfetch":
      label = "Fetch"
      icon = "globe"
      target = PhoneToolInfo.shortURL(input?["url"]?.stringValue ?? "")
    case "websearch":
      label = "Search"
      icon = "magnifyingglass"
      target = PhoneToolInfo.firstLine(input?["query"]?.stringValue ?? input?.firstString ?? "")
    case "glob":
      label = "Find"
      icon = "magnifyingglass"
      target = PhoneToolInfo.firstLine(input?["pattern"]?.stringValue ?? input?.firstString ?? "")
    case "grep":
      label = "Search"
      icon = "magnifyingglass"
      target = PhoneToolInfo.firstLine(input?["pattern"]?.stringValue ?? input?.firstString ?? "")
    case "list":
      label = "List"
      icon = "folder"
      target = shortPath.isEmpty ? PhoneToolInfo.firstLine(input?.firstString ?? "") : shortPath
    case "skill":
      label = "Skill"
      icon = "sparkles"
      target = PhoneToolInfo.firstLine(input?["name"]?.stringValue ?? input?["skill"]?.stringValue ?? input?.firstString ?? "")
    case "task":
      label = "Agent"
      icon = "arrow.triangle.branch"
      target = PhoneToolInfo.firstLine(input?["description"]?.stringValue ?? input?["prompt"]?.stringValue ?? "")
    case "todowrite":
      label = "Update todos"
      icon = "checklist"
    case "todoread":
      label = "Read todos"
      icon = "checklist"
    default:
      target = PhoneToolInfo.firstLine(input?.firstString ?? "")
    }

    let patch = PhoneToolInfo.extractPatch(from: block.state?.metadata)

    var inputTitle: String?
    var inputText: String?
    if patch == nil {
      if let command = input?["command"]?.stringValue ?? input?["code"]?.stringValue {
        inputTitle = lower == "execute" ? "CODE" : "COMMAND"
        inputText = PhoneToolInfo.truncate(command, 5000)
      } else if let old = input?["oldString"]?.stringValue, let new = input?["newString"]?.stringValue {
        inputTitle = "CHANGE"
        let removed = old.split(separator: "\n", omittingEmptySubsequences: false).map { "- \($0)" }.joined(separator: "\n")
        let added = new.split(separator: "\n", omittingEmptySubsequences: false).map { "+ \($0)" }.joined(separator: "\n")
        inputText = PhoneToolInfo.truncate(removed + "\n" + added, 5000)
      } else if let input {
        let pretty = input.prettyPrinted
        if !pretty.isEmpty, pretty != "{}" {
          inputTitle = "INPUT"
          inputText = PhoneToolInfo.truncate(pretty, 5000)
        }
      }
    }

    let outputs = (block.state?.content ?? [])
      .compactMap(\.text)
      .filter { !$0.isEmpty }
      .joined(separator: "\n")
      .trimmingCharacters(in: .whitespacesAndNewlines)

    let durationMs = PhoneFormat.milliseconds(
      from: block.time?.created,
      to: block.time?.completed ?? block.time?.ran
    )
    let duration = durationMs.map { PhoneFormat.duration(milliseconds: $0) }

    self.name = name
    self.label = label
    self.target = PhoneToolInfo.truncate(target, 90)
    self.icon = icon
    self.status = block.state?.status ?? ""
    self.duration = duration
    self.durationMs = durationMs
    self.inputTitle = inputTitle
    self.inputText = inputText
    self.patchText = patch.map { PhoneToolInfo.truncate($0, 8000) }
    self.outputText = outputs.isEmpty ? nil : PhoneToolInfo.truncate(outputs, 5000)
  }

  private static func extractPatch(from metadata: JSONValue?) -> String? {
    guard let metadata else { return nil }
    if let direct = metadata["patch"]?.stringValue, !direct.isEmpty { return direct }
    guard case let .array(files)? = metadata["files"] else { return nil }
    let patches = files.compactMap { file -> String? in
      guard let patch = file["patch"]?.stringValue, !patch.isEmpty else { return nil }
      return patch
    }
    return patches.isEmpty ? nil : patches.joined(separator: "\n")
  }

  private static func firstLine(_ text: String) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return "" }
    let line = trimmed.components(separatedBy: .newlines).first ?? trimmed
    let collapsed = line.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    let hasMore = trimmed.contains("\n")
    return hasMore ? collapsed + " …" : collapsed
  }

  private static func shortPath(_ path: String) -> String {
    let parts = path.split(separator: "/")
    guard !parts.isEmpty else { return "" }
    return parts.suffix(2).joined(separator: "/")
  }

  private static func shortURL(_ raw: String) -> String {
    guard let components = URLComponents(string: raw), let host = components.host else {
      return firstLine(raw)
    }
    let path = components.path == "/" ? "" : components.path
    return firstLine(host + path)
  }

  private static func truncate(_ text: String, _ limit: Int) -> String {
    guard text.count > limit else { return text }
    return String(text.prefix(limit)) + "\n…"
  }
}

enum PhoneFormat {
  static func milliseconds(from start: Double?, to end: Double?) -> Double? {
    guard let start, let end, end > start else { return nil }
    return end - start
  }

  static func duration(from start: Double?, to end: Double?) -> String? {
    milliseconds(from: start, to: end).map { duration(milliseconds: $0) }
  }

  static func duration(milliseconds: Double) -> String {
    if milliseconds < 1000 { return "\(Int(milliseconds))ms" }
    let seconds = milliseconds / 1000
    if seconds < 60 { return String(format: "%.1fs", seconds) }
    let minutes = Int(seconds / 60)
    let rest = Int(seconds) % 60
    return "\(minutes)m \(rest)s"
  }

  static func elapsed(from start: Date, to now: Date) -> String {
    let seconds = max(0, Int(now.timeIntervalSince(start)))
    if seconds >= 3600 {
      return String(format: "%d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
    }
    return String(format: "%d:%02d", seconds / 60, seconds % 60)
  }
}

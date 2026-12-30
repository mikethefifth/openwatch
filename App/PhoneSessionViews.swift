import SwiftUI

/// A session to open, used for notification and widget deep links.
struct SessionLink: Identifiable, Hashable {
  let id: String
}

/// Phone-side list of sessions, opened from the SESSIONS card.
struct PhoneSessionsView: View {
  @Bindable var model: PhoneModel
  @Environment(\.dismiss) private var dismiss
  @State private var snapshots: [SessionSnapshot] = []
  @State private var loading = true
  @State private var errorText: String?

  var body: some View {
    NavigationStack {
      ZStack {
        OCPhone.canvas.ignoresSafeArea()
        ScrollView {
          VStack(alignment: .leading, spacing: OWSpace.md) {
            if loading && snapshots.isEmpty {
              HStack(spacing: OWSpace.sm) {
                ProgressView().controlSize(.small)
                Text("Loading sessions…").font(OCPhone.body(13)).foregroundStyle(OCPhone.weak)
              }
            } else if let errorText {
              Text(errorText).font(OCPhone.body(13)).foregroundStyle(OCPhone.danger)
            } else if snapshots.isEmpty {
              Text("No sessions yet. Start one from the Watch or on your Mac.")
                .font(OCPhone.body(13)).foregroundStyle(OCPhone.weak)
            }
            ForEach(snapshots) { snapshot in
              NavigationLink(value: snapshot) {
                SessionRow(snapshot: snapshot)
              }
              .buttonStyle(.plain)
            }
          }
          .padding(.horizontal, OWSpace.lg)
          .padding(.vertical, OWSpace.md)
        }
        .refreshable { await load() }
      }
      .navigationTitle("Sessions")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .font(OCPhone.body(14, weight: .medium))
        }
      }
      .navigationDestination(for: SessionSnapshot.self) { snapshot in
        PhoneSessionDetailView(sessionID: snapshot.id, config: model.config, initial: snapshot)
      }
    }
    .preferredColorScheme(.dark)
    .tint(OCPhone.accent)
    .task { await load() }
  }

  private func load() async {
    guard let config = model.config else {
      errorText = "Pair a server first."
      loading = false
      return
    }
    loading = true
    defer { loading = false }
    do {
      let result = try await SnapshotService.load(config: config)
      snapshots = result.snapshot.snapshots.sorted(by: SnapshotService.ordering)
      errorText = nil
    } catch {
      if snapshots.isEmpty {
        errorText = (error as? LocalizedError)?.errorDescription ?? "Couldn’t load sessions"
      }
    }
  }
}

private struct SessionRow: View {
  let snapshot: SessionSnapshot

  var body: some View {
    VStack(alignment: .leading, spacing: OWSpace.xs) {
      HStack(spacing: OWSpace.sm) {
        Circle().fill(color).frame(width: OWSpace.sm, height: OWSpace.sm)
        Text(snapshot.state.label.uppercased())
          .font(OCPhone.mono(10)).tracking(1.2).foregroundStyle(color)
        Spacer()
        Text(snapshot.session.updatedAt, style: .relative)
          .font(OCPhone.body(11)).foregroundStyle(OCPhone.dim)
      }
      Text(snapshot.title)
        .font(OCPhone.body(15, weight: .semibold)).foregroundStyle(OCPhone.text)
        .lineLimit(1)
      if let preview = snapshot.preview, !preview.isEmpty {
        Text(preview)
          .font(OCPhone.body(12)).foregroundStyle(OCPhone.weak)
          .lineLimit(2)
      }
    }
    .phoneCard()
  }

  private var color: Color {
    switch snapshot.state {
    case .needsYou: OCPhone.accent
    case .working: OCPhone.ok
    case .failed: OCPhone.danger
    case .interrupted: OCPhone.weak
    case .idle: OCPhone.dim
    }
  }
}

/// Read a session, answer permissions and questions, stop a run or send a
/// prompt. Deep links from notifications, widgets and the Live Activity land
/// here.
struct PhoneSessionDetailView: View {
  let sessionID: String
  let config: ServerConfig?
  var initial: SessionSnapshot?
  @Environment(\.dismiss) private var dismiss

  @State private var snapshot: SessionSnapshot?
  @State private var messages: [TranscriptMessage] = []
  @State private var draft = ""
  @State private var sending = false
  @State private var actionInFlight: String?
  @State private var errorText: String?
  @State private var selections: [String: Set<String>] = [:]
  @State private var textAnswers: [String: String] = [:]
  @State private var boolAnswers: [String: Bool] = [:]
  @State private var tick = 0

  private var api: OpenCodeAPI? { config.map { OpenCodeAPI(config: $0) } }

  var body: some View {
    VStack(spacing: 0) {
      topBar
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: OWSpace.md) {
            if let errorText {
              Text(errorText)
                .font(OCPhone.body(12)).foregroundStyle(OCPhone.danger)
                .fixedSize(horizontal: false, vertical: true)
            }
            if let snapshot {
              requests(snapshot)
            }
            transcript
            Color.clear.frame(height: 1).id("bottom")
          }
          .padding(.horizontal, OWSpace.lg)
          .padding(.vertical, OWSpace.md)
        }
        .onChange(of: messages.count) { _, _ in
          withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
        }
      }
      composer
    }
    .background(OCPhone.canvas.ignoresSafeArea())
    .task(id: sessionID) { await poll() }
    .preferredColorScheme(.dark)
  }

  // MARK: Chrome

  private var topBar: some View {
    HStack(spacing: OWSpace.sm) {
      Button { dismiss() } label: {
        Image(systemName: "chevron.left")
          .font(.system(size: 16, weight: .semibold))
          .foregroundStyle(OCPhone.text)
          .frame(width: 44, height: 44, alignment: .leading)
      }
      .accessibilityLabel("Back")
      VStack(alignment: .leading, spacing: 0) {
        Text(snapshot?.title ?? "Session")
          .font(OCPhone.body(15, weight: .semibold)).foregroundStyle(OCPhone.text)
          .lineLimit(1)
        if let snapshot {
          Text(snapshot.state.label.uppercased())
            .font(OCPhone.mono(10)).tracking(1.2).foregroundStyle(OCPhone.weak)
        }
      }
      Spacer()
      if snapshot?.state == .working {
        Button {
          Task { await stop() }
        } label: {
          Text("Stop")
            .font(OCPhone.body(13, weight: .semibold))
            .foregroundStyle(OCPhone.danger)
            .padding(.horizontal, OWSpace.md)
            .padding(.vertical, OWSpace.sm)
        }
        .disabled(actionInFlight != nil)
      }
    }
    .padding(.horizontal, OWSpace.lg)
    .padding(.vertical, OWSpace.xs)
    .overlay(alignment: .bottom) { Divider().overlay(Color.white.opacity(0.06)) }
  }

  private var composer: some View {
    HStack(alignment: .bottom, spacing: OWSpace.sm) {
      TextField("Message \(snapshot?.title ?? "session")", text: $draft, axis: .vertical)
        .lineLimit(1...4)
        .font(OCPhone.body(15))
        .foregroundStyle(OCPhone.text)
        .padding(.horizontal, OWSpace.md)
        .padding(.vertical, OWSpace.sm)
        .background(RoundedRectangle(cornerRadius: OWRadius.lg, style: .continuous).fill(OCPhone.card))
        .overlay(RoundedRectangle(cornerRadius: OWRadius.lg, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        .disabled(config == nil)
      Button {
        Task { await send() }
      } label: {
        Image(systemName: "arrow.up.circle.fill")
          .font(.system(size: 32))
          .foregroundStyle(canSend ? OCPhone.accent : OCPhone.dim)
          .frame(width: 44, height: 44)
      }
      .disabled(!canSend)
      .accessibilityLabel("Send prompt")
    }
    .padding(.horizontal, OWSpace.lg)
    .padding(.vertical, OWSpace.sm)
    .overlay(alignment: .top) { Divider().overlay(Color.white.opacity(0.06)) }
  }

  private var canSend: Bool {
    config != nil && !sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  // MARK: Transcript

  private var transcript: some View {
    VStack(alignment: .leading, spacing: OWSpace.md) {
      if messages.isEmpty, let preview = snapshot?.preview, !preview.isEmpty {
        Text(preview).font(OCPhone.body(13)).foregroundStyle(OCPhone.weak)
      } else if messages.isEmpty {
        Text("No messages yet.").font(OCPhone.body(13)).foregroundStyle(OCPhone.weak)
      }
      ForEach(messages.reversed()) { message in
        messageRow(message)
      }
    }
  }

  @ViewBuilder
  private func messageRow(_ message: TranscriptMessage) -> some View {
    if message.type == "user" {
      let text = SnapshotService.clean(message.plainText)
      if !text.isEmpty {
        HStack {
          Spacer(minLength: 40)
          Text(text)
            .font(OCPhone.body(14, weight: .medium))
            .foregroundStyle(.black)
            .padding(.horizontal, OWSpace.md)
            .padding(.vertical, OWSpace.sm)
            .background(RoundedRectangle(cornerRadius: OWRadius.lg, style: .continuous).fill(OCPhone.accent))
        }
      }
    } else if message.type == "assistant" {
      let prose = SnapshotService.preview(from: [message]).trimmingCharacters(in: .whitespacesAndNewlines)
      if !prose.isEmpty {
        Text(prose)
          .font(OCPhone.body(14))
          .foregroundStyle(OCPhone.text)
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
      } else if let tool = message.toolLine {
        Label(tool, systemImage: "wrench.and.screwdriver")
          .font(OCPhone.mono(11, weight: .regular))
          .foregroundStyle(OCPhone.dim)
      }
    }
  }

  // MARK: Requests

  @ViewBuilder
  private func requests(_ snapshot: SessionSnapshot) -> some View {
    ForEach(snapshot.permissions) { permission in
      VStack(alignment: .leading, spacing: OWSpace.sm) {
        HStack(spacing: OWSpace.xs) {
          Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10, weight: .bold))
          Text(permission.action.uppercased())
            .font(OCPhone.mono(10)).tracking(1.2)
        }
        .foregroundStyle(OCPhone.accent)
        Text(permission.summary)
          .font(OCPhone.body(14, weight: .semibold))
          .foregroundStyle(OCPhone.text)
          .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: OWSpace.sm) {
          permissionButton("Allow once", decision: "once", permission: permission, prominent: true)
          permissionButton("Always", decision: "always", permission: permission)
          permissionButton("Reject", decision: "reject", permission: permission, destructive: true)
        }
      }
      .phoneCard()
    }
    ForEach(snapshot.forms) { form in
      formCard(form, directory: snapshot.session.directory)
    }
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
        .font(OCPhone.body(13, weight: .semibold))
        .foregroundStyle(prominent ? .black : (destructive ? OCPhone.danger : OCPhone.text))
        .frame(maxWidth: .infinity)
        .padding(.vertical, OWSpace.sm)
        .background(
          RoundedRectangle(cornerRadius: OWRadius.sm, style: .continuous)
            .fill(prominent ? OCPhone.accent : (destructive ? OCPhone.danger.opacity(0.12) : Color.white.opacity(0.06)))
        )
        .overlay(
          RoundedRectangle(cornerRadius: OWRadius.sm, style: .continuous)
            .strokeBorder(destructive ? OCPhone.danger.opacity(0.5) : Color.clear, lineWidth: 1)
        )
    }
    .buttonStyle(.plain)
    .disabled(actionInFlight != nil)
  }

  private func formCard(_ form: FormRequest, directory: String) -> some View {
    VStack(alignment: .leading, spacing: OWSpace.sm) {
      Text("QUESTION")
        .font(OCPhone.mono(10)).tracking(1.2).foregroundStyle(OCPhone.accent)
      Text(form.title)
        .font(OCPhone.body(14, weight: .semibold))
        .foregroundStyle(OCPhone.text)
        .fixedSize(horizontal: false, vertical: true)
      ForEach(form.fields ?? []) { field in
        formField(field)
      }
      Button {
        Task { await answer(form, directory: directory) }
      } label: {
        HStack(spacing: OWSpace.sm) {
          if actionInFlight == form.id { ProgressView().controlSize(.small) }
          Text("Send answer")
        }
        .font(OCPhone.body(13, weight: .semibold))
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity)
        .padding(.vertical, OWSpace.sm)
        .background(RoundedRectangle(cornerRadius: OWRadius.sm, style: .continuous).fill(OCPhone.accent))
      }
      .buttonStyle(.plain)
      .disabled(actionInFlight != nil || !isComplete(form))
      .opacity(isComplete(form) ? 1 : 0.5)
    }
    .phoneCard()
  }

  @ViewBuilder
  private func formField(_ field: FormField) -> some View {
    VStack(alignment: .leading, spacing: OWSpace.xs) {
      if let title = field.title, !title.isEmpty {
        Text(title).font(OCPhone.body(13, weight: .semibold)).foregroundStyle(OCPhone.text)
      }
      if let description = field.description, !description.isEmpty {
        Text(description).font(OCPhone.body(12)).foregroundStyle(OCPhone.weak)
          .fixedSize(horizontal: false, vertical: true)
      }
      if let options = field.choiceOptions, !options.isEmpty {
        ForEach(options) { option in
          Button {
            toggle(option, field: field)
          } label: {
            HStack(spacing: OWSpace.sm) {
              Image(systemName: selectionIcon(option, field: field))
                .foregroundStyle(isSelected(option, field: field) ? OCPhone.accent : OCPhone.dim)
              Text(option.label)
                .font(OCPhone.body(13))
                .foregroundStyle(OCPhone.text)
                .multilineTextAlignment(.leading)
              Spacer(minLength: 0)
            }
            .padding(.vertical, OWSpace.xs)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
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
        .font(OCPhone.body(13))
        .foregroundStyle(OCPhone.text)
        .padding(OWSpace.sm)
        .background(RoundedRectangle(cornerRadius: OWRadius.sm, style: .continuous).fill(Color.black.opacity(0.35)))
      }
    }
  }

  private func boolButton(_ title: String, value: Bool, field: FormField) -> some View {
    let selected = boolAnswers[field.key] == value
    return Button {
      boolAnswers[field.key] = value
    } label: {
      Text(title)
        .font(OCPhone.body(13, weight: .semibold))
        .foregroundStyle(selected ? .black : OCPhone.text)
        .frame(maxWidth: .infinity)
        .padding(.vertical, OWSpace.sm)
        .background(RoundedRectangle(cornerRadius: OWRadius.sm, style: .continuous).fill(selected ? OCPhone.accent : Color.white.opacity(0.06)))
    }
    .buttonStyle(.plain)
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
      await refresh()
    } catch {
      errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
  }

  private func send() async {
    guard let api else { return }
    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, !sending else { return }
    sending = true
    errorText = nil
    draft = ""
    defer { sending = false }
    do {
      _ = try await api.prompt(sessionID: sessionID, text: text)
      await refresh()
    } catch {
      draft = text
      errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
  }

  // MARK: Polling

  private func poll() async {
    if let initial { snapshot = initial }
    await refresh()
    await refreshAttention()
    while !Task.isCancelled {
      try? await Task.sleep(for: .seconds(2.5))
      guard !Task.isCancelled else { return }
      await refresh()
      tick += 1
      if tick % 2 == 0 { await refreshAttention() }
    }
  }

  private func refresh() async {
    guard let api else { return }
    if let latest = try? await api.session(id: sessionID) {
      let current = snapshot
      let state: RunState
      if current?.needsYou == true {
        state = .needsYou
      } else if latest.isRunning {
        state = .working
      } else if latest.outcome == "interrupted" {
        state = .interrupted
      } else if latest.outcome == "failed" || latest.outcome == "error" {
        state = .failed
      } else {
        state = .idle
      }
      snapshot = SessionSnapshot(
        session: latest,
        state: state,
        preview: current?.preview,
        userPreview: current?.userPreview,
        permissions: current?.permissions ?? [],
        forms: current?.forms ?? []
      )
    }
    if let fetched = try? await api.messages(sessionID: sessionID, limit: 40) {
      messages = fetched
    }
  }

  private func refreshAttention() async {
    guard let config else { return }
    if let result = try? await SnapshotService.load(config: config),
       let match = result.snapshot.snapshots.first(where: { $0.id == sessionID }) {
      snapshot = match
    }
  }
}

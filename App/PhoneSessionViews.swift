import SwiftUI

/// A session to open, used for notification and widget deep links.
struct SessionLink: Identifiable, Hashable {
  let id: String
}

/// Every push in the phone app goes through one value-based navigation path.
/// Mixing destination-based and value-based links in one stack makes SwiftUI
/// reset the stack, so all rows use `NavigationLink(value:)`.
enum PhoneRoute: Hashable {
  case sessions
  case watch
  case server
  case notifications
  case refresh
  case appearance
  case tokenPass
  case watchLog
  case session(String)
}

/// Phone-side list of sessions, pushed from the SESSIONS card. Uses a native
/// inset-grouped list and pushes a chat onto the same navigation stack.
struct PhoneSessionsView: View {
  @Bindable var model: PhoneModel
  @State private var snapshots: [SessionSnapshot] = []
  @State private var loading = true
  @State private var errorText: String?

  var body: some View {
    List {
      if loading && snapshots.isEmpty {
        HStack(spacing: OWSpace.sm) {
          ProgressView().controlSize(.small)
          Text("Loading sessions…").font(.subheadline).foregroundStyle(.secondary)
        }
      } else if let errorText {
        Text(errorText).font(.subheadline).foregroundStyle(OCPhone.danger)
      } else if snapshots.isEmpty {
        Text("No sessions yet. Start one from the Watch or on your Mac.")
          .font(.subheadline).foregroundStyle(.secondary)
      }
      ForEach(snapshots) { snapshot in
        NavigationLink(value: PhoneRoute.session(snapshot.id)) {
          SessionRow(snapshot: snapshot)
        }
      }
    }
    .listStyle(.insetGrouped)
    .refreshable { await load() }
    .navigationTitle("Sessions")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .navigationBar)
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
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 6) {
        Circle().fill(color).frame(width: 8, height: 8)
        Text(snapshot.state.label)
          .font(.caption.weight(.semibold))
          .foregroundStyle(color)
        Spacer()
        Text(snapshot.session.updatedAt, style: .relative)
          .font(.caption)
          .foregroundStyle(.tertiary)
      }
      Text(snapshot.title)
        .font(.body.weight(.semibold))
        .foregroundStyle(.primary)
        .lineLimit(2)
      if let preview = snapshot.preview, !preview.isEmpty {
        Text(preview)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .lineLimit(2)
      }
    }
    .padding(.vertical, 4)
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

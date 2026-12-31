import SwiftUI

/// Pushed list of Watch failures and breadcrumbs, shareable from the toolbar.
struct WatchLogView: View {
  let events: [WatchEvent]
  var onClear: () -> Void

  var body: some View {
    List {
      if events.isEmpty {
        Text("No Watch errors yet.")
          .foregroundStyle(.secondary)
      }
      ForEach(events) { event in
        VStack(alignment: .leading, spacing: 4) {
          HStack {
            Text(event.kind.capitalized)
              .font(.caption.weight(.semibold))
              .foregroundStyle(event.kind == "trace" ? Color.secondary : OCPhone.accent)
            Spacer()
            Text(event.date.formatted(date: .abbreviated, time: .shortened))
              .font(.caption)
              .foregroundStyle(.tertiary)
          }
          Text(event.message)
            .font(event.kind == "trace" ? .subheadline : .subheadline.weight(.medium))
            .foregroundStyle(event.kind == "trace" ? .secondary : .primary)
            .fixedSize(horizontal: false, vertical: true)
          if let detail = event.detail, !detail.isEmpty {
            Text(detail)
              .font(.caption.monospaced())
              .foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .padding(.vertical, 4)
      }
    }
    .listStyle(.insetGrouped)
    .navigationTitle("Watch Log")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        ShareLink(item: exportText)
          .disabled(events.isEmpty)
      }
      ToolbarItem(placement: .bottomBar) {
        Button("Clear", role: .destructive, action: onClear)
          .disabled(events.isEmpty)
      }
    }
  }

  private var exportText: String {
    events.map { event in
      let date = event.date.formatted(date: .abbreviated, time: .standard)
      return "[\(date)] \(event.kind): \(event.message)\(event.detail.map { " — \($0)" } ?? "")"
    }
    .joined(separator: "\n")
  }
}

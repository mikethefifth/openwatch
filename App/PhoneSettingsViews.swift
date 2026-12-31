import SwiftUI
import UIKit

/// Settings-style icon tile: a small rounded square with a white glyph, like
/// the icons in Apple's Settings and Watch apps.
struct SettingsIcon: View {
  let systemName: String
  let tint: Color
  var glyph: Color = .white
  var size: CGFloat = 29

  var body: some View {
    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
      .fill(tint)
      .frame(width: size, height: size)
      .overlay {
        Image(systemName: systemName)
          .font(.system(size: size * 0.48, weight: .semibold))
          .foregroundStyle(glyph)
      }
      .accessibilityHidden(true)
  }
}

/// One standard inset-grouped row: icon, title, optional trailing value.
struct SettingsRow: View {
  let icon: String
  let tint: Color
  var glyph: Color = .white
  let title: String
  var value: String? = nil
  var valueColor: Color = .secondary
  var titleColor: Color = .primary

  var body: some View {
    HStack(spacing: 12) {
      SettingsIcon(systemName: icon, tint: tint, glyph: glyph)
      Text(title)
        .font(.body)
        .foregroundStyle(titleColor)
        .lineLimit(1)
      Spacer(minLength: 8)
      if let value {
        Text(value)
          .font(.subheadline)
          .foregroundStyle(valueColor)
          .lineLimit(1)
      }
    }
    .frame(minHeight: 40)
  }
}

// MARK: - Apple Watch

struct WatchDetailView: View {
  @Bindable var model: PhoneModel

  var body: some View {
    List {
      Section {
        HStack(spacing: 16) {
          SettingsIcon(systemName: "applewatch", tint: .gray, size: 46)
          VStack(alignment: .leading, spacing: 2) {
            Text(model.watch.summary)
              .font(.headline)
            if let sent = model.sentToWatchAt {
              Text("Synced \(sent.formatted(date: .omitted, time: .shortened))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
          }
        }
        .padding(.vertical, 4)
      } footer: {
        if let footer = watchFooter {
          Text(footer)
        }
      }

      if model.watch.installed {
        Section {
          Button {
            model.resendToWatch()
          } label: {
            Label("Send Again", systemImage: "arrow.clockwise")
          }
        }
      }
    }
    .listStyle(.insetGrouped)
    .navigationTitle("Apple Watch")
    .navigationBarTitleDisplayMode(.inline)
  }

  private var watchFooter: String? {
    if !model.watch.supported { return nil }
    if !model.watch.paired { return "Pair an Apple Watch in the Watch app." }
    if !model.watch.installed { return "Install OpenWatch from the Watch app." }
    return nil
  }
}

// MARK: - Server

struct ServerDetailView: View {
  @Bindable var model: PhoneModel
  @Environment(\.dismiss) private var dismiss
  @State private var showScan = false
  @State private var confirmUnpair = false

  var body: some View {
    List {
      Section {
        HStack(spacing: 14) {
          SettingsIcon(systemName: "server.rack", tint: .blue, size: 42)
          VStack(alignment: .leading, spacing: 2) {
            Text(model.config?.displayName ?? "Server")
              .font(.headline)
            Text(model.config?.displayAddress ?? "")
              .font(.subheadline.monospaced())
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
          Spacer(minLength: 8)
          HStack(spacing: 5) {
            Circle().fill(statusColor).frame(width: 7, height: 7)
            Text(statusText)
              .font(.subheadline)
              .foregroundStyle(statusColor)
          }
        }
        .padding(.vertical, 4)

        if let version = model.info?.version {
          LabeledContent("Version", value: version)
        }
        if let config = model.config, config.urls.count > 1 {
          LabeledContent("Addresses", value: "\(config.urls.count)")
        }
      }

      if case let .failed(message) = model.status {
        Section {
          Text(message)
            .font(.subheadline)
            .foregroundStyle(OCPhone.danger)
        }
      }

      Section {
        Button {
          Task { await model.verify() }
        } label: {
          Label("Check Connection", systemImage: "arrow.clockwise")
        }
        Button {
          showScan = true
        } label: {
          Label("Pair Another Server", systemImage: "qrcode.viewfinder")
        }
      }

      Section {
        Button(role: .destructive) {
          confirmUnpair = true
        } label: {
          Text("Unpair")
        }
      } footer: {
        Text("Works over your local network or an opencode pair --remote tunnel.")
      }
    }
    .listStyle(.insetGrouped)
    .navigationTitle("Server")
    .navigationBarTitleDisplayMode(.inline)
    .sheet(isPresented: $showScan) {
      ScanPairingView(model: model)
    }
    .alert("Unpair this server?", isPresented: $confirmUnpair) {
      Button("Cancel", role: .cancel) {}
      Button("Unpair", role: .destructive) {
        model.unpair()
        dismiss()
      }
    } message: {
      Text("This iPhone forgets the server. You can restore it from the Watch later.")
    }
  }

  private var statusText: String {
    switch model.status {
    case .connected: "Connected"
    case .failed: "Offline"
    case .checking: "Checking…"
    case .idle: "Not Paired"
    }
  }

  private var statusColor: Color {
    switch model.status {
    case .connected: OCPhone.ok
    case .failed: OCPhone.danger
    case .checking, .idle: .secondary
    }
  }
}

// MARK: - Refresh

struct RefreshDetailView: View {
  @Bindable var model: PhoneModel

  var body: some View {
    List {
      Section {
        ForEach(RefreshCadence.allCases) { cadence in
          Button {
            model.setCadence(cadence)
          } label: {
            HStack {
              Text(cadence.label)
                .foregroundStyle(.primary)
              Spacer()
              if model.cadence == cadence {
                Image(systemName: "checkmark")
                  .font(.body.weight(.semibold))
                  .foregroundStyle(OCPhone.accent)
              }
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
      } footer: {
        Text("How often the Watch checks while a run is active. Idle and Low Power Mode back off automatically.")
      }
    }
    .listStyle(.insetGrouped)
    .navigationTitle("Refresh")
    .navigationBarTitleDisplayMode(.inline)
  }
}

// MARK: - Appearance

struct AppearanceDetailView: View {
  @Bindable var model: PhoneModel
  private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)

  var body: some View {
    List {
      Section {
        LazyVGrid(columns: columns, spacing: 12) {
          ForEach(AccentTheme.presets, id: \.self) { hex in
            let selected = model.accentHex == hex
            Button {
              model.setAccent(hex)
            } label: {
              Circle()
                .fill(Color(hex: hex))
                .frame(width: 38, height: 38)
                .overlay {
                  if selected {
                    Image(systemName: "checkmark")
                      .font(.system(size: 14, weight: .bold))
                      .foregroundStyle(Self.contrastColor(for: hex))
                  }
                }
                .overlay {
                  Circle()
                    .strokeBorder(
                      Color.primary.opacity(selected ? 0.9 : 0.08),
                      lineWidth: selected ? 2 : 1
                    )
                    .padding(-3)
                }
                .frame(width: 48, height: 48)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(hex)
            .accessibilityAddTraits(selected ? .isSelected : [])
          }
        }
        .padding(.vertical, 4)

        ColorPicker("Custom Color", selection: Binding(
          get: { AccentStore.shared.color },
          set: { model.setAccent(AccentTheme.hex(from: $0)) }
        ))
        .tint(OCPhone.accent)
      } footer: {
        Text("Used across the Watch, widgets and complications.")
      }

      if model.accentHex != AccentTheme.defaultHex {
        Section {
          Button("Reset to Default") {
            model.resetAccent()
          }
        }
      }
    }
    .listStyle(.insetGrouped)
    .navigationTitle("Appearance")
    .navigationBarTitleDisplayMode(.inline)
  }

  private static func contrastColor(for hex: String) -> Color {
    var value = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if value.hasPrefix("#") { value.removeFirst() }
    var raw: UInt64 = 0
    Scanner(string: value).scanHexInt64(&raw)
    let red = Double((raw >> 16) & 0xFF) / 255
    let green = Double((raw >> 8) & 0xFF) / 255
    let blue = Double(raw & 0xFF) / 255
    let luminance = 0.299 * red + 0.587 * green + 0.114 * blue
    return luminance > 0.62 ? .black : .white
  }
}

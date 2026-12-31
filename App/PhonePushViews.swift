import SwiftUI
import UIKit

/// Native settings page for phone and Watch notifications, pushed from the
/// main Notifications row.
struct NotificationsDetailView: View {
  @Bindable var model: PhoneModel
  @State private var showClearToken = false

  var body: some View {
    List {
      Section {
        LabeledContent("Permission", value: phonePermission)
        switch model.pushAuthorization {
        case .authorized, .provisional, .ephemeral:
          Button {
            model.sendLocalTestNotification()
          } label: {
            Label("Send Test Notification", systemImage: "bell.badge")
          }
          if let token = model.phonePushToken {
            LabeledContent("APNs Token", value: "Ends with \(token.suffix(6))")
          }
          if model.phonePushToken != nil, model.isConfigured, model.pushAuthorization == .authorized {
            LabeledContent("Mac Relay", value: model.macPhonePushReady ? "Ready" : "Waiting")
            if model.macPhonePushReady {
              Button {
                Task { await model.sendMacPhoneTest() }
              } label: {
                Label("Test from Mac", systemImage: "paperplane")
              }
            }
          }
        case .denied:
          Button {
            if let url = URL(string: UIApplication.openSettingsURLString) {
              UIApplication.shared.open(url)
            }
          } label: {
            Label("Open iOS Settings", systemImage: "gear")
          }
        default:
          Button {
            Task { await model.enablePhoneNotifications() }
          } label: {
            HStack(spacing: 8) {
              if model.pushBusy { ProgressView().controlSize(.small) }
              Text(model.pushBusy ? "Requesting…" : "Enable Notifications")
            }
          }
          .disabled(model.pushBusy)
        }
      } header: {
        Text("This iPhone")
      } footer: {
        if let footer = phoneFooter {
          Text(footer)
        }
      }

      if model.pushToken != nil {
        Section {
          Toggle("Watch Notifications", isOn: Binding(
            get: { model.notificationsEnabled },
            set: { model.setNotifications($0) }
          ))
          .tint(OCPhone.accent)
          .disabled(model.notificationsBusy)

          if let quietUntil = model.quietUntil, quietUntil > Date() {
            LabeledContent("Quiet Until", value: quietUntil.formatted(date: .omitted, time: .shortened))
          }

          if let token = model.pushToken {
            LabeledContent("Watch Token", value: "Ends with \(token.suffix(6))")
          }

          Button {
            model.updateMacToken()
          } label: {
            HStack(spacing: 8) {
              if model.tokenSyncBusy { ProgressView().controlSize(.small) }
              Text("Update Mac Token")
            }
          }
          .disabled(model.tokenSyncBusy)

          Button(role: .destructive) {
            showClearToken = true
          } label: {
            Text("Clear Mac Token")
          }
          .disabled(model.tokenSyncBusy)

          Button {
            model.sendTestPush()
          } label: {
            HStack(spacing: 8) {
              if model.testPushBusy { ProgressView().controlSize(.small) }
              Text(model.testPushBusy ? "Sending…" : "Send Test Notification")
            }
          }
          .disabled(model.testPushBusy)
        } header: {
          Text("Apple Watch")
        } footer: {
          if let footer = watchFooter {
            Text(footer)
          }
        }
      }

      if !notificationErrors.isEmpty {
        Section {
          ForEach(Array(notificationErrors.enumerated()), id: \.offset) { _, error in
            Text(error)
              .font(.footnote)
              .foregroundStyle(OCPhone.danger)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
    }
    .listStyle(.insetGrouped)
    .navigationTitle("Notifications")
    .navigationBarTitleDisplayMode(.inline)
    .alert("Clear the Mac’s Watch token?", isPresented: $showClearToken) {
      Button("Cancel", role: .cancel) {}
      Button("Clear Token", role: .destructive) { model.clearMacToken() }
    } message: {
      Text("Watch notifications stop until you tap Update Mac Token again.")
    }
  }

  private var phonePermission: String {
    switch model.pushAuthorization {
    case .authorized, .provisional, .ephemeral: "Allowed"
    case .denied: "Off"
    case .notDetermined: "Not Enabled"
    @unknown default: "Unknown"
    }
  }

  private var phoneFooter: String? {
    if model.testPushSentAt != nil {
      return "Test notification sent. Tap it to open the session."
    }
    if model.macTestSentAt != nil {
      return "The Mac sent a test alert to this iPhone."
    }
    switch model.pushAuthorization {
    case .authorized, .provisional, .ephemeral:
      return "Tap a notification to open its session."
    case .denied:
      return "Notifications are off in iPhone Settings."
    default:
      return "Allow session alerts on this iPhone."
    }
  }

  private var watchFooter: String? {
    if let status = model.tokenSyncStatus { return status }
    if model.testPushSentAt != nil { return "Sent to your Watch." }
    if !model.notificationsEnabled { return "Watch alerts are off." }
    return "Update the Mac token after reinstalling the Watch app."
  }

  private var notificationErrors: [String] {
    [model.pushError, model.notificationsError, model.tokenSyncError, model.testPushError]
      .compactMap { value in
        guard let value, !value.isEmpty else { return nil }
        return value
      }
  }
}

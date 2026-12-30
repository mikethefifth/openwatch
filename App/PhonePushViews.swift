import SwiftUI
import UIKit

struct PhoneSessionsCard: View {
  let open: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: OWSpace.md) {
      Text("SESSIONS").font(OCPhone.mono(11)).tracking(1.4).foregroundStyle(OCPhone.dim)
      Text("Read a session, approve requests, answer questions, stop a run or send a prompt from the phone.")
        .font(OCPhone.body(13))
        .foregroundStyle(OCPhone.weak)
        .fixedSize(horizontal: false, vertical: true)
      Button(action: open) {
        Label("Open sessions", systemImage: "list.bullet.rectangle")
          .font(OCPhone.body(15, weight: .semibold))
          .frame(maxWidth: .infinity)
          .padding(.vertical, OWSpace.xs)
      }
      .buttonStyle(.borderedProminent)
      .tint(OCPhone.accent)
      .foregroundStyle(.black)
    }
    .phoneCard()
  }
}

struct PhoneNotificationsCard: View {
  @Bindable var model: PhoneModel

  var body: some View {
    VStack(alignment: .leading, spacing: OWSpace.md) {
      Text("PHONE NOTIFICATIONS").font(OCPhone.mono(11)).tracking(1.4).foregroundStyle(OCPhone.dim)
      Text("Session alerts on this iPhone, with a tap that opens the session. Allowing notifications registers this phone with APNs.")
        .font(OCPhone.body(13))
        .foregroundStyle(OCPhone.weak)
        .fixedSize(horizontal: false, vertical: true)

      HStack(spacing: OWSpace.sm) {
        Circle().fill(statusColor).frame(width: OWSpace.sm, height: OWSpace.sm)
        Text(statusText).font(OCPhone.body(13, weight: .medium)).foregroundStyle(statusColor)
      }

      switch model.pushAuthorization {
      case .authorized, .provisional, .ephemeral:
        Button {
          model.sendLocalTestNotification()
        } label: {
          Label("Send test notification", systemImage: "bell.badge")
            .font(OCPhone.body(13, weight: .medium))
        }
        .buttonStyle(.bordered)
        .tint(OCPhone.accent)
        if model.localTestSentAt != nil {
          Text("Test notification arrives in about 3 seconds. Tap it to open the session.")
            .font(OCPhone.body(12, weight: .medium))
            .foregroundStyle(OCPhone.ok)
            .fixedSize(horizontal: false, vertical: true)
        }
      case .denied:
        Button {
          if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
          }
        } label: {
          Text("Open Settings")
            .font(OCPhone.body(13, weight: .medium))
        }
        .buttonStyle(.bordered)
        .tint(OCPhone.accent)
      default:
        Button {
          Task { await model.enablePhoneNotifications() }
        } label: {
          HStack(spacing: OWSpace.sm) {
            if model.pushBusy { ProgressView().controlSize(.small) }
            Text(model.pushBusy ? "Requesting…" : "Enable notifications")
          }
          .font(OCPhone.body(15, weight: .semibold))
          .frame(maxWidth: .infinity)
          .padding(.vertical, OWSpace.xs)
        }
        .buttonStyle(.borderedProminent)
        .tint(OCPhone.accent)
        .foregroundStyle(.black)
        .disabled(model.pushBusy)
      }

      if let token = model.phonePushToken, model.pushAuthorization == .authorized {
        Text("APNs token ends with \(token.suffix(6))")
          .font(OCPhone.mono(11, weight: .regular))
          .foregroundStyle(OCPhone.dim)
      }
      if model.phonePushToken != nil, model.isConfigured, model.pushAuthorization == .authorized {
        HStack(spacing: OWSpace.xs) {
          Image(systemName: model.macPhonePushReady ? "checkmark.circle.fill" : "circle.dashed")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(model.macPhonePushReady ? OCPhone.ok : OCPhone.dim)
          Text(model.macPhonePushReady ? "The Mac sends alerts to this phone" : "Waiting for the Mac to accept the phone token")
            .font(OCPhone.body(12, weight: .medium))
            .foregroundStyle(model.macPhonePushReady ? OCPhone.ok : OCPhone.dim)
            .fixedSize(horizontal: false, vertical: true)
        }
        if model.macPhonePushReady {
          Button {
            Task { await model.sendMacPhoneTest() }
          } label: {
            Label("Test from Mac", systemImage: "paperplane")
              .font(OCPhone.body(13, weight: .medium))
          }
          .buttonStyle(.bordered)
          .tint(OCPhone.accent)
          if model.macTestSentAt != nil {
            Text("The Mac sent a test alert to this iPhone.")
              .font(OCPhone.body(12, weight: .medium))
              .foregroundStyle(OCPhone.ok)
          }
        }
      }
      if let error = model.pushError {
        Text(error)
          .font(OCPhone.body(12))
          .foregroundStyle(OCPhone.danger)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .phoneCard()
  }

  private var statusText: String {
    switch model.pushAuthorization {
    case .authorized, .provisional, .ephemeral: "Notifications allowed"
    case .denied: "Notifications are off in Settings"
    case .notDetermined: "Not enabled yet"
    @unknown default: "Unknown"
    }
  }

  private var statusColor: Color {
    switch model.pushAuthorization {
    case .authorized, .provisional, .ephemeral: OCPhone.ok
    case .denied: OCPhone.danger
    default: OCPhone.weak
    }
  }
}

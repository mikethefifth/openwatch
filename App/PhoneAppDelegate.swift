import BackgroundTasks
import UIKit
import UserNotifications

/// Holds the one PhoneModel the app delegate and background tasks need to
/// reach. SwiftUI creates the model; the delegate is created before it.
@MainActor
enum PhoneRuntime {
  static weak var model: PhoneModel?
}

/// App delegate for the things SwiftUI's App lifecycle doesn't cover: APNs
/// registration, notification presentation and taps, and background refresh.
@MainActor
final class PhoneAppDelegate: NSObject, UIApplicationDelegate {
  static let refreshTaskID = "com.freddymurrays.ocwatch.refresh"
  static weak var current: PhoneAppDelegate?

  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    Self.current = self
    UNUserNotificationCenter.current().delegate = self
    BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTaskID, using: nil) { task in
      guard let refresh = task as? BGAppRefreshTask else {
        task.setTaskCompleted(success: false)
        return
      }
      Task { @MainActor in
        await Self.runBackgroundRefresh(refresh)
      }
    }
    return true
  }

  /// Opportunistic refresh while the app is in the background: updates the
  /// glance, widgets, Live Activity and Token Pass usage.
  private static func runBackgroundRefresh(_ task: BGAppRefreshTask) async {
    let work = Task { @MainActor () -> Bool in
      guard let model = PhoneRuntime.model, model.config != nil else { return false }
      await model.refreshNow()
      if model.hasUsageKey { await model.refreshUsage() }
      return true
    }
    task.expirationHandler = {
      work.cancel()
    }
    let finished = await work.value
    task.setTaskCompleted(success: finished)
    PhoneRuntime.model?.scheduleBackgroundRefresh()
  }
}

extension PhoneAppDelegate: UNUserNotificationCenterDelegate {
  /// A tap on a session notification lands in that session.
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let info = response.notification.request.content.userInfo
    let sessionID = (info["sessionID"] as? String) ?? (info["sessionId"] as? String)
    if let sessionID {
      Task { @MainActor in
        SessionRouter.shared.route(sessionID)
      }
    }
    completionHandler()
  }

  /// Show the banner and play the sound even while the app is open.
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .sound, .list])
  }
}

extension PhoneAppDelegate {
  nonisolated func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    let token = deviceToken.map { String(format: "%02x", $0) }.joined()
    Task { @MainActor in
      PhoneRuntime.model?.didRegisterPushToken(token)
    }
  }

  nonisolated func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
    let message = error.localizedDescription
    Task { @MainActor in
      PhoneRuntime.model?.didFailPushRegistration(message)
    }
  }

  /// Silent push (`content-available: 1`) wakes the app to refresh the glance,
  /// widgets and Live Activity without showing anything.
  nonisolated func application(
    _ application: UIApplication,
    didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) {
    // The completion handler is only ever called from the main-actor task below.
    nonisolated(unsafe) let completion = completionHandler
    Task { @MainActor in
      guard let model = PhoneRuntime.model else {
        completion(.noData)
        return
      }
      await model.refreshNow()
      completion(.newData)
    }
  }
}

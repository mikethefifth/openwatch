import SwiftUI

@main
struct PhoneApp: App {
  @UIApplicationDelegateAdaptor(PhoneAppDelegate.self) private var appDelegate
  @State private var model = PhoneModel()

  var body: some Scene {
    WindowGroup {
      ContentView(model: model)
        .tint(OCPhone.accent)
        .preferredColorScheme(.dark)
    }
  }
}

import SwiftUI
import WidgetKit

@main
struct OCPhoneWidgets: WidgetBundle {
  var body: some Widget {
    SessionsWidget()
    VercelWidget()
    SessionLiveActivity()
  }
}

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

enum WidgetPalette {
  static let canvas = Color(red: 0.0706, green: 0.0706, blue: 0.0706)
  static let card = Color(red: 0.13, green: 0.13, blue: 0.13)
  static let text = Color(red: 0.95, green: 0.95, blue: 0.95)
  static let weak = Color(red: 0.62, green: 0.62, blue: 0.62)
  static let dim = Color(red: 0.42, green: 0.42, blue: 0.42)
  static let ok = Color(red: 0.56, green: 0.85, blue: 0.60)
  static let warn = Color(red: 1.0, green: 0.45, blue: 0.42)
  static var accent: Color { Color(hex: AccentTheme.hex) }
}

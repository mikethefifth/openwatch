import SwiftUI

/// OpenWatch design tokens for the iPhone app, its widgets and the Live
/// Activity. Apple HIG is the base (semantic colour, Dynamic Type scale,
/// 44pt touch targets); the spacing rhythm follows the 4/8pt scales used by
/// Fluent 2, Atlassian and Carbon. See docs/design-system.md.
///
/// One scale only: every gap, padding and inset is a multiple of 4.
enum OWSpace {
  static let xs: CGFloat = 4
  static let sm: CGFloat = 8
  static let md: CGFloat = 12
  static let lg: CGFloat = 16
  static let xl: CGFloat = 20
  static let xxl: CGFloat = 24
  static let xxxl: CGFloat = 32
}

/// Concentric radii for controls and cards.
enum OWRadius {
  static let sm: CGFloat = 8
  static let md: CGFloat = 12
  static let lg: CGFloat = 16
  static let xl: CGFloat = 20
}

/// Semantic colour roles. Both the app and the widget extension read these,
/// so a status colour means the same thing on every surface.
enum OWColor {
  static let canvas = Color(red: 0.0706, green: 0.0706, blue: 0.0706)
  static let surface = Color(red: 0.11, green: 0.11, blue: 0.11)
  static let textPrimary = Color(red: 0.95, green: 0.95, blue: 0.95)
  static let textSecondary = Color(red: 0.62, green: 0.62, blue: 0.62)
  static let textTertiary = Color(red: 0.42, green: 0.42, blue: 0.42)
  static var accent: Color { Color(hex: AccentTheme.hex) }
  static let success = Color(red: 0.56, green: 0.85, blue: 0.60)
  static let warning = Color(red: 0.96, green: 0.77, blue: 0.26)
  static let danger = Color(red: 1.0, green: 0.45, blue: 0.42)
  static let track = Color.white.opacity(0.12)

  /// Usage meters shift green → amber → red at 70% and 90%.
  static func meter(_ fraction: Double) -> Color {
    if fraction >= 0.9 { return danger }
    if fraction >= 0.7 { return warning }
    return success
  }
}

/// Type scale for widgets and Live Activities (system fonts; widgets do not
/// register OpenMono). Six sizes, no in-between values:
/// display 30 · metric 24 · title 17 · body 15 · footnote 13 · caption 12.
/// The 10pt monospaced `label` is only for uppercase section headers.
enum OWType {
  enum Size: CGFloat {
    case caption = 12
    case footnote = 13
    case body = 15
    case title = 17
    case metric = 24
    case display = 30
  }

  static func text(_ size: Size, _ weight: Font.Weight = .regular) -> Font {
    .system(size: size.rawValue, weight: weight)
  }

  /// Rounded figures for numbers and headlines, as in Apple's fitness and
  /// weather surfaces.
  static func rounded(_ size: Size, _ weight: Font.Weight = .semibold) -> Font {
    .system(size: size.rawValue, weight: weight, design: .rounded)
  }

  static func mono(_ size: Size, _ weight: Font.Weight = .medium) -> Font {
    .system(size: size.rawValue, weight: weight, design: .monospaced)
  }

  /// Uppercase section label: 10pt mono, 1.2 tracking.
  static let label = Font.system(size: 10, weight: .semibold, design: .monospaced)
  static let labelTracking: CGFloat = 1.2
  /// Wordmark glyphs (">_", "OPENWATCH") are the only 13pt mono use.
  static let glyph = Font.system(size: 13, weight: .heavy, design: .monospaced)
  static let statusGlyph = Font.system(size: 13, weight: .semibold)
}

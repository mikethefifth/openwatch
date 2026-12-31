import SwiftUI

enum OCPhone {
  @MainActor static var accent: Color { AccentStore.shared.color }
  // Semantic colours come from the shared tokens (PhoneShared/OpenWatchDesign.swift)
  // so the app, widgets and Live Activity cannot drift apart.
  static let canvas = OWColor.canvas
  static let card = OWColor.surface
  static let text = OWColor.textPrimary
  static let bodyText = OWColor.bodyText
  static let weak = OWColor.textSecondary
  static let dim = OWColor.textTertiary
  static let userBubble = OWColor.userBubble
  static let danger = OWColor.danger
  static let ok = OWColor.success

  /// Body copy is SF Pro on the system text styles, so every label scales with
  /// Dynamic Type. Call sites keep passing a size; it is mapped to the nearest
  /// text style rather than hard-coded.
  static func body(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
    .system(style(for: size), weight: weight)
  }

  /// SF Mono for addresses, keys and uppercase section labels.
  static func mono(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
    .system(style(for: size), design: .monospaced, weight: weight)
  }

  private static func style(for size: CGFloat) -> Font.TextStyle {
    switch size {
    case ..<12: .caption2
    case ..<13: .caption
    case ..<15: .footnote
    case ..<16: .subheadline
    case ..<17: .callout
    case ..<20: .headline
    case ..<24: .title3
    case ..<28: .title2
    default: .title
    }
  }
}

extension View {
  func phoneCard() -> some View {
    self
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 20, style: .continuous)
          .fill(OCPhone.card)
          .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
              .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
          )
      )
  }
}

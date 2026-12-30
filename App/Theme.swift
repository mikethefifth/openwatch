import SwiftUI

enum OCPhone {
  @MainActor static var accent: Color { AccentStore.shared.color }
  // Semantic colours come from the shared tokens (PhoneShared/OpenWatchDesign.swift)
  // so the app, widgets and Live Activity cannot drift apart.
  static let canvas = OWColor.canvas
  static let card = OWColor.surface
  static let text = OWColor.textPrimary
  static let weak = OWColor.textSecondary
  static let dim = OWColor.textTertiary
  static let danger = OWColor.danger
  static let ok = OWColor.success

  /// OpenMono everywhere: headings, body and buttons share one voice.
  static func body(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
    .custom(openMono(weight), size: size)
  }

  static func mono(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
    .custom(openMono(weight), size: size)
  }

  private static func openMono(_ weight: Font.Weight) -> String {
    switch weight {
    case .light, .thin, .ultraLight: OpenMonoFont.regular
    case .medium: OpenMonoFont.medium
    case .semibold: OpenMonoFont.semibold
    case .bold, .heavy, .black: OpenMonoFont.bold
    default: OpenMonoFont.regular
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

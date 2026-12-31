import SwiftUI

/// The OpenWatch mark: two overlapping rings whose intersection is a leaf,
/// with two smaller leaves on the stem. Drawn from the same circular geometry
/// as the app icons (`scripts/make-icon.swift`), so the mark in the UI and the
/// icon on the Home Screen and Watch are one logo.
///
/// All geometry is in the icon's 1024x1024 coordinate space, with y pointing
/// up so it matches the Core Graphics renderer.
struct OpenWatchMark: View {
  /// Draws the dark canvas and soft ring glows behind the mark, as on the app
  /// icon. Leave false on dark app surfaces.
  var showsBackground = false

  private static let canvas = Color(red: 0.0706, green: 0.0706, blue: 0.0706)
  private static let peach = Color(red: 0.98, green: 0.698, blue: 0.514)
  private static let sage = Color(red: 0.56, green: 0.85, blue: 0.60)
  private static let mint = Color(red: 0.74, green: 0.93, blue: 0.78)

  private static let side: CGFloat = 1024
  private static let cy: CGFloat = 548
  private static let radius: CGFloat = 246
  private static let offset: CGFloat = 150
  private static let strokeWidth: CGFloat = 30
  private static let left = CGPoint(x: 512 - offset, y: cy)
  private static let right = CGPoint(x: 512 + offset, y: cy)
  private static let halfLength = sqrt(radius * radius - offset * offset)

  var body: some View {
    Canvas { context, size in
      let scale = min(size.width, size.height) / Self.side
      context.translateBy(x: (size.width - Self.side * scale) / 2, y: (size.height + Self.side * scale) / 2)
      context.scaleBy(x: scale, y: -scale)

      if showsBackground {
        context.fill(Path(CGRect(x: 0, y: 0, width: Self.side, height: Self.side)), with: .color(Self.canvas))
        if #available(iOS 18.2, watchOS 11.2, *) {
          for (center, color) in [(Self.left, Self.peach), (Self.right, Self.sage)] {
            context.fill(
              Path(ellipseIn: Self.circle(center, radius: 520)),
              with: .radialGradient(
                Gradient(colors: [color.opacity(0.16), color.opacity(0)]),
                startCenter: center, startRadius: 0, endCenter: center, endRadius: 520
              )
            )
          }
        }
      }

      for (center, color) in [(Self.left, Self.peach), (Self.right, Self.sage)] {
        context.fill(Path(ellipseIn: Self.circle(center, radius: Self.radius)), with: .color(color.opacity(0.09)))
      }

      let leaf = Self.leafPath(center: CGPoint(x: 512, y: Self.cy), length: Self.halfLength * 2, width: (Self.radius - Self.offset) * 2, angle: .pi / 2)
      context.fill(
        leaf,
        with: .linearGradient(
          Gradient(colors: [Self.mint, Self.sage]),
          startPoint: CGPoint(x: 512, y: Self.cy + Self.halfLength),
          endPoint: CGPoint(x: 512, y: Self.cy - Self.halfLength)
        )
      )

      context.stroke(
        Self.line(from: CGPoint(x: 512, y: Self.cy + Self.halfLength - 26), to: CGPoint(x: 512, y: Self.cy - Self.halfLength + 26)),
        with: .color(Self.canvas), style: StrokeStyle(lineWidth: 13, lineCap: .round)
      )
      context.stroke(
        Self.line(from: CGPoint(x: 512, y: Self.cy - Self.halfLength + 4), to: CGPoint(x: 512, y: Self.cy - Self.halfLength - 120)),
        with: .color(Self.sage), style: StrokeStyle(lineWidth: 18, lineCap: .round)
      )

      for (center, color) in [(Self.left, Self.peach), (Self.right, Self.sage)] {
        context.stroke(
          Path(ellipseIn: Self.circle(center, radius: Self.radius)),
          with: .color(color), style: StrokeStyle(lineWidth: Self.strokeWidth)
        )
      }

      Self.drawLeaf(context: &context, center: CGPoint(x: 606, y: 386), length: 200, width: 90, angle: 0.55, color: Self.peach, veinWidth: 9)
      Self.drawLeaf(context: &context, center: CGPoint(x: 418, y: 386), length: 200, width: 90, angle: .pi - 0.55, color: Self.mint, veinWidth: 9)
    }
    .aspectRatio(1, contentMode: .fit)
    .accessibilityElement()
    .accessibilityLabel("OpenWatch")
  }

  private static func circle(_ center: CGPoint, radius: CGFloat) -> CGRect {
    CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
  }

  private static func line(from start: CGPoint, to end: CGPoint) -> Path {
    var path = Path()
    path.move(to: start)
    path.addLine(to: end)
    return path
  }

  private static func leafPath(center: CGPoint, length: CGFloat, width: CGFloat, angle: CGFloat) -> Path {
    let r = (length * length + width * width) / (4 * width)
    let c = (length * length - width * width) / (4 * width)
    let steps = 200
    var points: [CGPoint] = []
    for i in 0...steps {
      let x = -length / 2 + length * CGFloat(i) / CGFloat(steps)
      points.append(CGPoint(x: x, y: -c + sqrt(max(0, r * r - x * x))))
    }
    for i in 0...steps {
      let x = length / 2 - length * CGFloat(i) / CGFloat(steps)
      points.append(CGPoint(x: x, y: c - sqrt(max(0, r * r - x * x))))
    }
    let transform = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle)
    var path = Path()
    path.move(to: points[0].applying(transform))
    for point in points.dropFirst() { path.addLine(to: point.applying(transform)) }
    path.closeSubpath()
    return path
  }

  private static func drawLeaf(context: inout GraphicsContext, center: CGPoint, length: CGFloat, width: CGFloat, angle: CGFloat, color: Color, veinWidth: CGFloat) {
    context.fill(leafPath(center: center, length: length, width: width, angle: angle), with: .color(color))
    let reach = length * (0.5 - 0.08)
    let transform = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle)
    let start = CGPoint(x: -reach, y: 0).applying(transform)
    let end = CGPoint(x: reach, y: 0).applying(transform)
    context.stroke(line(from: start, to: end), with: .color(canvas), style: StrokeStyle(lineWidth: veinWidth, lineCap: .round))
  }
}

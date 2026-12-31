import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Renders the OpenWatch app mark: two overlapping rings whose intersection is
// a leaf, with two smaller leaves on the stem. All shapes are generated from
// circular geometry, so the iPhone icon, the Watch icon set and the in-app
// `OpenWatchMark` always match. Run from the repository root:
//
//   swift scripts/make-icon.swift
//
// The Watch assets fit inside the circular icon mask: the mark's widest point
// is ~83% of the diameter and its stem stays well inside the safe area.

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let phoneIcon = root.appendingPathComponent("App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png")
let watchDir = root.appendingPathComponent("Watch/Assets.xcassets/AppIcon.appiconset")

let canvasSide: CGFloat = 1024
let canvas = CGColor(red: 0.0706, green: 0.0706, blue: 0.0706, alpha: 1)
let peach = CGColor(red: 0.98, green: 0.698, blue: 0.514, alpha: 1)
let sage = CGColor(red: 0.56, green: 0.85, blue: 0.60, alpha: 1)
let mint = CGColor(red: 0.74, green: 0.93, blue: 0.78, alpha: 1)

func leafPath(center: CGPoint, length: CGFloat, width: CGFloat, angle: CGFloat) -> CGPath {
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
  let path = CGMutablePath()
  path.move(to: points[0].applying(transform))
  for point in points.dropFirst() { path.addLine(to: point.applying(transform)) }
  path.closeSubpath()
  return path
}

func drawLeaf(_ ctx: CGContext, center: CGPoint, length: CGFloat, width: CGFloat, angle: CGFloat, fill: CGColor, veinWidth: CGFloat) {
  ctx.addPath(leafPath(center: center, length: length, width: width, angle: angle))
  ctx.setFillColor(fill)
  ctx.fillPath()

  let inset: CGFloat = 0.08
  let transform = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle)
  let reach = length * (0.5 - inset)
  let start = CGPoint(x: -reach, y: 0).applying(transform)
  let end = CGPoint(x: reach, y: 0).applying(transform)
  ctx.setStrokeColor(canvas)
  ctx.setLineWidth(veinWidth)
  ctx.setLineCap(.round)
  ctx.move(to: start)
  ctx.addLine(to: end)
  ctx.strokePath()
}

func renderIcon(pixels: Int) -> CGImage {
  let ctx = CGContext(
    data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
  )!
  let scale = CGFloat(pixels) / canvasSide
  ctx.scaleBy(x: scale, y: scale)

  ctx.setFillColor(canvas)
  ctx.fill(CGRect(x: 0, y: 0, width: canvasSide, height: canvasSide))

  let cy: CGFloat = 548
  let radius: CGFloat = 246
  let offset: CGFloat = 150
  let strokeWidth: CGFloat = 30
  let left = CGPoint(x: 512 - offset, y: cy)
  let right = CGPoint(x: 512 + offset, y: cy)

  for (center, color) in [(left, peach), (right, sage)] {
    let glow = CGGradient(
      colorsSpace: CGColorSpaceCreateDeviceRGB(),
      colors: [color.copy(alpha: 0.16)!, color.copy(alpha: 0)!] as CFArray,
      locations: [0, 1]
    )!
    ctx.drawRadialGradient(
      glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: 520, options: []
    )
  }

  for (center, color) in [(left, peach), (right, sage)] {
    ctx.setFillColor(color.copy(alpha: 0.09)!)
    ctx.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
  }

  let halfLength = sqrt(radius * radius - offset * offset)
  let leafLength = halfLength * 2
  let leafWidth = (radius - offset) * 2
  ctx.saveGState()
  ctx.addPath(leafPath(center: CGPoint(x: 512, y: cy), length: leafLength, width: leafWidth, angle: .pi / 2))
  ctx.clip()
  let leafGradient = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [mint, sage] as CFArray, locations: [0, 1]
  )!
  ctx.drawLinearGradient(
    leafGradient,
    start: CGPoint(x: 512, y: cy + halfLength),
    end: CGPoint(x: 512, y: cy - halfLength),
    options: []
  )
  ctx.restoreGState()

  ctx.setStrokeColor(canvas)
  ctx.setLineWidth(13)
  ctx.setLineCap(.round)
  ctx.move(to: CGPoint(x: 512, y: cy + halfLength - 26))
  ctx.addLine(to: CGPoint(x: 512, y: cy - halfLength + 26))
  ctx.strokePath()

  ctx.setStrokeColor(sage)
  ctx.setLineWidth(18)
  ctx.setLineCap(.round)
  ctx.move(to: CGPoint(x: 512, y: cy - halfLength + 4))
  ctx.addLine(to: CGPoint(x: 512, y: cy - halfLength - 120))
  ctx.strokePath()

  for (center, color) in [(left, peach), (right, sage)] {
    ctx.setStrokeColor(color)
    ctx.setLineWidth(strokeWidth)
    ctx.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
  }

  drawLeaf(ctx, center: CGPoint(x: 606, y: 386), length: 200, width: 90, angle: 0.55, fill: peach, veinWidth: 9)
  drawLeaf(ctx, center: CGPoint(x: 418, y: 386), length: 200, width: 90, angle: .pi - 0.55, fill: mint, veinWidth: 9)

  return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) {
  guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fatalError("could not open \(url.path)")
  }
  CGImageDestinationAddImage(destination, image, nil)
  guard CGImageDestinationFinalize(destination) else { fatalError("could not write \(url.path)") }
  print("wrote \(url.lastPathComponent) at \(image.width)x\(image.height)")
}

writePNG(renderIcon(pixels: 1024), to: phoneIcon)

let watchIcons: [(name: String, pixels: Int)] = [
  ("watch-marketing-1024.png", 1024),
  ("watch-129@2x.png", 258),
  ("watch-117@2x.png", 234),
  ("watch-108@2x.png", 216),
  ("watch-98@2x.png", 196),
  ("watch-86@2x.png", 172),
  ("watch-54@2x.png", 108),
  ("watch-51@2x.png", 102),
  ("watch-50@2x.png", 100),
  ("watch-46@2x.png", 92),
  ("watch-44@2x.png", 88),
  ("watch-40@2x.png", 80),
  ("watch-29@3x.png", 87),
  ("watch-29@2x.png", 58),
  ("watch-27.5@2x.png", 55),
  ("watch-24@2x.png", 48),
]

for icon in watchIcons {
  writePNG(renderIcon(pixels: icon.pixels), to: watchDir.appendingPathComponent(icon.name))
}

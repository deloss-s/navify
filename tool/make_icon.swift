// Draws the app icon: `swift tool/make_icon.swift`.
//
// Writes every size macOS needs from the chosen variant, and all three
// variants to docs/icons for comparison.
import AppKit

let coral = NSColor(red: 1, green: 0.56, blue: 0.42, alpha: 1)
let plum = NSColor(red: 0.55, green: 0.23, blue: 0.37, alpha: 1)
let night = NSColor(red: 0.09, green: 0.095, blue: 0.12, alpha: 1)
let cream = NSColor(red: 0.98, green: 0.95, blue: 0.91, alpha: 1)

func bar(_ x: CGFloat, _ from: CGFloat, _ to: CGFloat, _ width: CGFloat) {
  NSBezierPath(
    roundedRect: NSRect(x: x - width / 2, y: from, width: width, height: to - from),
    xRadius: width / 2, yRadius: width / 2
  ).fill()
}

/// Seven sound bars that together look like the letter N.
func waveN() {
  cream.setFill()
  let spans: [(CGFloat, CGFloat)] = [
    (290, 734), (470, 734), (400, 664), (330, 594), (290, 554), (290, 734),
  ]
  for (i, span) in spans.enumerated() { bar(312 + CGFloat(i) * 80, span.0, span.1, 48) }
}

/// A compass needle on a record.
func compass() {
  let center = NSPoint(x: 512, y: 512)
  func ring(_ radius: CGFloat, _ color: NSColor) {
    color.setFill()
    NSBezierPath(
      ovalIn: NSRect(
        x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    ).fill()
  }
  ring(296, cream)
  for (direction, color) in [(CGFloat(1), coral), (-1, night)] {
    let needle = NSBezierPath()
    needle.move(to: NSPoint(x: 512 + 150 * direction, y: 512 + 190 * direction))
    needle.line(to: NSPoint(x: 512 - 62, y: 512 + 50))
    needle.line(to: NSPoint(x: 512 + 62, y: 512 - 50))
    needle.close()
    color.setFill()
    needle.fill()
  }
  ring(30, cream)
}

/// A play triangle that sends out waves.
func beacon() {
  let triangle = NSBezierPath()
  triangle.move(to: NSPoint(x: 330, y: 352))
  triangle.line(to: NSPoint(x: 330, y: 672))
  triangle.line(to: NSPoint(x: 580, y: 512))
  triangle.close()
  triangle.lineJoinStyle = .round
  triangle.lineWidth = 50
  cream.setFill()
  cream.setStroke()
  triangle.fill()
  triangle.stroke()
  for radius in [CGFloat(150), 250] {
    let arc = NSBezierPath()
    arc.appendArc(
      withCenter: NSPoint(x: 520, y: 512), radius: radius, startAngle: -42, endAngle: 42)
    arc.lineWidth = 46
    arc.lineCapStyle = .round
    arc.stroke()
  }
}

func render(_ size: Int, _ colors: [NSColor], _ draw: () -> Void) -> Data {
  let image = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
  let scale = NSAffineTransform()
  scale.scale(by: CGFloat(size) / 1024)
  scale.concat()
  // The margins and the rounding of macOS icons.
  let tile = NSBezierPath(
    roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
  NSGradient(colors: colors)!.draw(in: tile, angle: -60)
  draw()
  NSGraphicsContext.restoreGraphicsState()
  return image.representation(using: .png, properties: [:])!
}

let variants: [(String, [NSColor], () -> Void)] = [
  ("wave-n", [coral, plum], waveN),
  ("compass", [coral, plum], compass),
  ("beacon", [plum, night], beacon),
]
let chosen = variants[0]

try FileManager.default.createDirectory(atPath: "docs/icons", withIntermediateDirectories: true)
for (name, colors, draw) in variants {
  try render(512, colors, draw).write(to: URL(fileURLWithPath: "docs/icons/\(name).png"))
}
for size in [16, 32, 64, 128, 256, 512, 1024] {
  let path = "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_\(size).png"
  try render(size, chosen.1, chosen.2).write(to: URL(fileURLWithPath: path))
}

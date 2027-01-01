// Draws the app icon: `swift tool/make_icon.swift`.
//
// Writes every size macOS and Windows need, docs/icon.png, and the banner that
// stands for the app on the home screen of a TV. Phones draw the same bars from android/app/src/main/res/drawable/ic_launcher_*.xml.
import AppKit

let top = NSColor(red: 0.13, green: 0.13, blue: 0.14, alpha: 1)
let bottom = NSColor(red: 0.03, green: 0.03, blue: 0.035, alpha: 1)
// Green in lib/ui/theme.dart, #1ED760.
let green = NSColor(red: 0.118, green: 0.843, blue: 0.376, alpha: 1)

func bar(_ x: CGFloat, _ from: CGFloat, _ to: CGFloat, _ width: CGFloat) {
  NSBezierPath(
    roundedRect: NSRect(x: x - width / 2, y: from, width: width, height: to - from),
    xRadius: width / 2, yRadius: width / 2
  ).fill()
}

/// Sound bars that together look like the letter N.
func drawBars() {
  green.setFill()
  let spans: [(CGFloat, CGFloat)] = [
    (290, 734), (470, 734), (400, 664), (330, 594), (290, 554), (290, 734),
  ]
  for (i, span) in spans.enumerated() { bar(312 + CGFloat(i) * 80, span.0, span.1, 48) }
}

/// Icons of macOS have margins, those of Windows ([fill]) do not.
func bitmap(_ size: Int, fill: Bool = false) -> NSBitmapImageRep {
  let image = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
  let scale = NSAffineTransform()
  scale.scale(by: CGFloat(size) / (fill ? 824 : 1024))
  if fill { scale.translateX(by: -100, yBy: -100) }
  scale.concat()
  // The margins and the rounding of macOS icons.
  let tile = NSBezierPath(
    roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
  NSGradient(colors: [top, bottom])!.draw(in: tile, angle: -90)
  drawBars()
  NSGraphicsContext.restoreGraphicsState()
  return image
}

func png(_ size: Int) -> Data {
  bitmap(size).representation(using: .png, properties: [:])!
}

/// The bars and the name, 16:9, as Android TV wants it.
func banner(_ width: Int) -> Data {
  let image = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: width * 9 / 16, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
  let scale = NSAffineTransform()
  scale.scale(by: CGFloat(width) / 320)
  scale.concat()
  NSGradient(colors: [top, bottom])!.draw(in: NSRect(x: 0, y: 0, width: 320, height: 180), angle: -90)
  let name = NSAttributedString(
    string: "Navify",
    attributes: [
      .font: NSFont(
        descriptor: NSFontDescriptor(fontAttributes: [
          .family: "Inter", .traits: [NSFontDescriptor.TraitKey.weight: NSFont.Weight.bold],
        ]), size: 50)!,
      .foregroundColor: NSColor.white, .kern: -1.5,
    ])
  // The bars are 448 wide and 444 high, from (288, 290).
  let bars: CGFloat = 0.17
  let gap: CGFloat = 18
  let left = (320 - 448 * bars - gap - name.size().width) / 2
  name.draw(at: NSPoint(x: left + 448 * bars + gap, y: 90 - name.size().height / 2))
  let move = NSAffineTransform()
  move.translateX(by: left - 288 * bars, yBy: 90 - 512 * bars)
  move.scale(by: bars)
  move.concat()
  drawBars()
  NSGraphicsContext.restoreGraphicsState()
  return image.representation(using: .png, properties: [:])!
}

func bytes<T: FixedWidthInteger>(_ value: T) -> Data {
  withUnsafeBytes(of: value.littleEndian) { Data($0) }
}

/// One size of an .ico file. The largest is a PNG, and the others are bitmaps,
/// which older parts of Windows insist on.
func icoImage(_ image: NSBitmapImageRep) -> Data {
  let size = image.pixelsWide
  if size == 256 { return image.representation(using: .png, properties: [:])! }
  var data = bytes(UInt32(40)) + bytes(Int32(size)) + bytes(Int32(size * 2))
  data += bytes(UInt16(1)) + bytes(UInt16(32)) + Data(count: 24)
  for y in stride(from: size - 1, through: 0, by: -1) {
    for x in 0..<size {
      let color = image.colorAt(x: x, y: y)!
      for part in [
        color.blueComponent, color.greenComponent, color.redComponent, color.alphaComponent,
      ] { data.append(UInt8((part * 255).rounded())) }
    }
  }
  // The mask of old times: one bit a pixel, in rows of whole 32 bits.
  return data + Data(count: (size + 31) / 32 * 4 * size)
}

func ico(_ images: [NSBitmapImageRep]) -> Data {
  var header = bytes(UInt16(0)) + bytes(UInt16(1)) + bytes(UInt16(images.count))
  var body = Data()
  for image in images {
    let data = icoImage(image)
    let side = UInt8(truncatingIfNeeded: image.pixelsWide)  // 0 means 256
    header += Data([side, side, 0, 0]) + bytes(UInt16(1)) + bytes(UInt16(32))
    header += bytes(UInt32(data.count)) + bytes(UInt32(6 + images.count * 16 + body.count))
    body += data
  }
  return header + body
}

CTFontManagerRegisterFontsForURL(
  URL(fileURLWithPath: "assets/fonts/Inter.ttf") as CFURL, .process, nil)
for (density, width) in [("xhdpi", 320), ("xxxhdpi", 640)] {
  let folder = "android/app/src/main/res/drawable-\(density)"
  try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
  try banner(width).write(to: URL(fileURLWithPath: "\(folder)/banner.png"))
}
try png(512).write(to: URL(fileURLWithPath: "docs/icon.png"))
for size in [16, 32, 64, 128, 256, 512, 1024] {
  let path = "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_\(size).png"
  try png(size).write(to: URL(fileURLWithPath: path))
}
try ico([16, 20, 24, 32, 40, 48, 64, 256].map { bitmap($0, fill: true) })
  .write(to: URL(fileURLWithPath: "windows/runner/resources/app_icon.ico"))

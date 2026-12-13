// アプリのアイコンを作る：GitHub の PR の記号（octicons の git-pull-request）を、角の丸い四角に白で置く。
import AppKit
let args = CommandLine.arguments
let svgPath = args[1], outDir = args[2]
var svg = try! String(contentsOfFile: svgPath, encoding: .utf8)
svg = svg.replacingOccurrences(of: "<path ", with: "<path fill=\"#ffffff\" ")
let glyph = NSImage(data: svg.data(using: .utf8)!)!
for (name, px) in [("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
                   ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256),
                   ("icon_256x256@2x", 512), ("icon_512x512", 512), ("icon_512x512@2x", 1024)] {
  let s = CGFloat(px)
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  let inset = s * 0.1, box = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
  let bg = NSBezierPath(roundedRect: box, xRadius: box.width * 0.225, yRadius: box.width * 0.225)
  NSGradient(starting: NSColor(srgbRed: 0.15, green: 0.65, blue: 0.27, alpha: 1),
             ending: NSColor(srgbRed: 0.10, green: 0.50, blue: 0.21, alpha: 1))!.draw(in: bg, angle: -90)
  let g = box.width * 0.56
  glyph.draw(in: NSRect(x: box.midX - g / 2, y: box.midY - g / 2, width: g, height: g))
  NSGraphicsContext.restoreGraphicsState()
  try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(outDir)/\(name).png"))
}

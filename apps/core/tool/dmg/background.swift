import AppKit

// Finder uses points. Supply both representations for standard and Retina displays.
let size = NSSize(width: 680, height: 442)
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}
let ink = color(0x292C25), green = color(0x4C795A), muted = color(0x55564E)
func label(_ string: String, top: CGFloat, points: CGFloat, weight: NSFont.Weight, tint: NSColor) {
    let text = NSAttributedString(string: string, attributes: [
        .font: NSFont.systemFont(ofSize: points, weight: weight), .foregroundColor: tint
    ])
    let extent = text.size()
    precondition(extent.width <= 596)
    text.draw(at: NSPoint(x: (size.width - extent.width) / 2, y: size.height - top - extent.height))
}

for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
        pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
        bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    color(0xF6F2E8).setFill()
    NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
    label("Install Core", top: 25, points: 32, weight: .bold, tint: ink)
    label("Drag Core to Applications, eject the disk, then open your copy.",
          top: 72, points: 16, weight: .medium, tint: muted)

    // The actual app and Applications icons are Finder items at (172, 185) and (508, 185).
    let arrow = NSBezierPath()
    arrow.lineWidth = 5
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    let y = size.height - 185
    arrow.move(to: NSPoint(x: 291, y: y))
    arrow.line(to: NSPoint(x: 389, y: y))
    arrow.move(to: NSPoint(x: 371, y: y + 18))
    arrow.line(to: NSPoint(x: 389, y: y))
    arrow.line(to: NSPoint(x: 371, y: y - 18))
    green.setStroke()
    arrow.stroke()

    color(0xEEE8DC).setFill()
    NSBezierPath(roundedRect: NSRect(x: 28, y: 30, width: 624, height: 114),
                 xRadius: 20, yRadius: 20).fill()
    label("Keep Core up to date", top: 315,
          points: 17, weight: .semibold, tint: ink)
    label("In Core, choose the Applications folder where you placed the app.",
          top: 347, points: 15, weight: .regular, tint: muted)
    label("For a personal install, drag Core to Applications in your home folder.",
          top: 370, points: 15, weight: .regular, tint: muted)
    NSGraphicsContext.restoreGraphicsState()
    bitmap.size = size
    let name = scale == 1 ? "background.tiff" : "background@2x.tiff"
    try bitmap.representation(using: .tiff, properties: [:])!.write(to: directory.appendingPathComponent(name))
}

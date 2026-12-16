import AppKit

// Draw the app mark at each native resolution, including the 16 pt Finder icon.
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func draw(_ pixels: Int, to file: URL) throws {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    defer { NSGraphicsContext.restoreGraphicsState() }
    let g = context.cgContext
    g.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    let bounds = NSRect(x: 100, y: 100, width: 824, height: 824)
    let tile = NSBezierPath(roundedRect: bounds, xRadius: 186, yRadius: 186)
    g.saveGState()
    g.setShadow(offset: CGSize(width: 0, height: -CGFloat(pixels) / 60),
                blur: CGFloat(pixels) / 25, color: NSColor.black.withAlphaComponent(0.22).cgColor)
    NSColor.systemBlue.setFill()
    tile.fill()
    g.restoreGState()
    NSGradient(colors: [
        NSColor(srgbRed: 74 / 255, green: 184 / 255, blue: 1, alpha: 1),
        NSColor(srgbRed: 32 / 255, green: 137 / 255, blue: 252 / 255, alpha: 1),
        NSColor(srgbRed: 18 / 255, green: 85 / 255, blue: 212 / 255, alpha: 1)
    ])!.draw(in: tile, angle: -70)

    // Keep both ends clear of the checkmark, even at small Finder sizes.
    let arc: (start: CGFloat, end: CGFloat, width: CGFloat) = switch pixels {
    case ..<32: (64, 357, 68)
    case ..<64: (60, 362, 64)
    default: (58.5, 364, 64)
    }
    let ring = NSBezierPath()
    ring.appendArc(withCenter: NSPoint(x: 499, y: 502), radius: 247, startAngle: arc.start, endAngle: arc.end)
    ring.lineWidth = arc.width
    ring.lineCapStyle = .round
    NSColor.white.withAlphaComponent(0.80).setStroke()
    ring.stroke()
    let check = NSBezierPath()
    check.move(to: NSPoint(x: 384, y: 514))
    check.line(to: NSPoint(x: 493, y: 404))
    check.line(to: NSPoint(x: 793, y: 732))
    check.lineWidth = 88
    check.lineJoinStyle = .round
    check.lineCapStyle = .round
    NSColor.white.setStroke()
    check.stroke()
    context.flushGraphics()
    try bitmap.representation(using: .png, properties: [:])!.write(to: file)
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 1 ? "" : "@2x"
        try draw(size * scale, to: folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}

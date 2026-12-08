// Renders the LemonFile app icon: a lemon-yellow folder with a leaf, on a
// Mediterranean-blue tile (Menton: lemons and sea).
//
// Usage:
//   swift scripts/make-icon.swift <output-dir>            → <output-dir>/AppIcon.iconset
//   swift scripts/make-icon.swift <output-dir> --preview  → also <output-dir>/icon-preview.png (1024px)
import AppKit

let args = CommandLine.arguments
let out = URL(fileURLWithPath: args.count > 1 ? args[1] : "build")
let wantPreview = args.contains("--preview")

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

/// Draws the icon into the current context, in a 1024×1024 coordinate space.
func drawIcon() {
    // Tile: macOS icon grid (824pt body inside 1024, continuous-ish corners).
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)

    NSGraphicsContext.saveGraphicsState()
    let tileShadow = NSShadow()
    tileShadow.shadowColor = color(0x000000, 0.28)
    tileShadow.shadowBlurRadius = 28
    tileShadow.shadowOffset = NSSize(width: 0, height: -12)
    tileShadow.set()
    color(0x2F86D6).setFill()
    tilePath.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Sea gradient + a soft highlight at the top.
    NSGradient(colors: [color(0x6CC6F5), color(0x2F86D6), color(0x1F63B8)],
               atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
        .draw(in: tilePath, angle: -90)
    NSGraphicsContext.saveGraphicsState()
    tilePath.addClip()
    NSGradient(colors: [color(0xFFFFFF, 0.28), color(0xFFFFFF, 0)])!
        .draw(in: NSRect(x: 100, y: 600, width: 824, height: 324), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Folder geometry.
    let body = NSRect(x: 222, y: 250, width: 580, height: 400)
    let back = NSBezierPath()
    // Back panel with tab on the left.
    let r: CGFloat = 46
    back.move(to: NSPoint(x: body.minX, y: body.minY + r))
    back.line(to: NSPoint(x: body.minX, y: body.maxY + 40))
    back.curve(to: NSPoint(x: body.minX + r, y: body.maxY + 40 + r),
               controlPoint1: NSPoint(x: body.minX, y: body.maxY + 40 + r * 0.55),
               controlPoint2: NSPoint(x: body.minX + r * 0.45, y: body.maxY + 40 + r))
    back.line(to: NSPoint(x: body.minX + 190, y: body.maxY + 40 + r))
    back.curve(to: NSPoint(x: body.minX + 250, y: body.maxY + 40),
               controlPoint1: NSPoint(x: body.minX + 222, y: body.maxY + 40 + r),
               controlPoint2: NSPoint(x: body.minX + 228, y: body.maxY + 40))
    back.line(to: NSPoint(x: body.maxX - r, y: body.maxY + 40))
    back.curve(to: NSPoint(x: body.maxX, y: body.maxY + 40 - r),
               controlPoint1: NSPoint(x: body.maxX - r * 0.45, y: body.maxY + 40),
               controlPoint2: NSPoint(x: body.maxX, y: body.maxY + 40 - r * 0.55))
    back.line(to: NSPoint(x: body.maxX, y: body.minY + r))
    back.close()

    // Leaf (drawn before the front panel so it tucks behind it).
    NSGraphicsContext.saveGraphicsState()
    let xf = NSAffineTransform()
    xf.translateX(by: body.maxX - 150, yBy: body.maxY + 92)
    xf.rotate(byDegrees: 28)
    xf.concat()
    let leaf = NSBezierPath()
    leaf.move(to: NSPoint(x: -120, y: 0))
    leaf.curve(to: NSPoint(x: 120, y: 0), controlPoint1: NSPoint(x: -60, y: 92), controlPoint2: NSPoint(x: 70, y: 82))
    leaf.curve(to: NSPoint(x: -120, y: 0), controlPoint1: NSPoint(x: 70, y: -82), controlPoint2: NSPoint(x: -60, y: -92))
    leaf.close()
    let leafShadow = NSShadow()
    leafShadow.shadowColor = color(0x0B3D1A, 0.35)
    leafShadow.shadowBlurRadius = 14
    leafShadow.shadowOffset = NSSize(width: 0, height: -6)
    leafShadow.set()
    color(0x3FA34D).setFill()
    leaf.fill()
    NSGradient(colors: [color(0x7DD36B), color(0x2E8B3E)])!.draw(in: leaf, angle: -70)
    let vein = NSBezierPath()
    vein.move(to: NSPoint(x: -105, y: 0))
    vein.curve(to: NSPoint(x: 105, y: 4), controlPoint1: NSPoint(x: -30, y: 10), controlPoint2: NSPoint(x: 40, y: 10))
    vein.lineWidth = 7
    vein.lineCapStyle = .round
    color(0xD9F5C8, 0.75).setStroke()
    vein.stroke()
    NSGraphicsContext.restoreGraphicsState()

    // Back panel.
    NSGradient(colors: [color(0xF5B800), color(0xE29A00)])!.draw(in: back, angle: -90)

    // Front panel with a soft shadow.
    let front = NSBezierPath(roundedRect: NSRect(x: body.minX, y: body.minY, width: body.width, height: body.height - 18),
                             xRadius: r, yRadius: r)
    NSGraphicsContext.saveGraphicsState()
    let frontShadow = NSShadow()
    frontShadow.shadowColor = color(0x7A4A00, 0.35)
    frontShadow.shadowBlurRadius = 22
    frontShadow.shadowOffset = NSSize(width: 0, height: 10)
    frontShadow.set()
    color(0xFFD23F).setFill()
    front.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [color(0xFFE477), color(0xFFCB2B), color(0xF7B500)],
               atLocations: [0, 0.5, 1], colorSpace: .sRGB)!.draw(in: front, angle: -90)

    // Lemon-slice emblem on the front.
    let c = NSPoint(x: body.midX, y: body.minY + (body.height - 18) / 2 - 6)
    let rind = NSBezierPath(ovalIn: NSRect(x: c.x - 92, y: c.y - 92, width: 184, height: 184))
    color(0xFFFFFF, 0.92).setFill()
    rind.fill()
    let flesh = NSBezierPath(ovalIn: NSRect(x: c.x - 76, y: c.y - 76, width: 152, height: 152))
    color(0xFFF2A8).setFill()
    flesh.fill()
    // Segments.
    color(0xFFFFFF, 0.95).setStroke()
    for i in 0..<8 {
        let a = CGFloat(i) * .pi / 4
        let seg = NSBezierPath()
        seg.move(to: c)
        seg.line(to: NSPoint(x: c.x + cos(a) * 74, y: c.y + sin(a) * 74))
        seg.lineWidth = 8
        seg.lineCapStyle = .round
        seg.stroke()
    }
    let pith = NSBezierPath(ovalIn: NSRect(x: c.x - 13, y: c.y - 13, width: 26, height: 26))
    color(0xFFFFFF).setFill()
    pith.fill()
}

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    ctx.imageInterpolation = .high
    let scale = CGFloat(px) / 1024
    ctx.cgContext.scaleBy(x: scale, y: scale)
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let iconset = out.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
if wantPreview {
    try render(1024).write(to: out.appendingPathComponent("icon-preview.png"))
}
print(iconset.path)

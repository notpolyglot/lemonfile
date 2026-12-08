// Generates simple illustrated "photos" for the screenshot demo folder.
// Usage: swift scripts/make-demo-images.swift <dir>
import AppKit

let dir = URL(fileURLWithPath: CommandLine.arguments[1])

func color(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

struct Scene {
    let name: String
    let sky: [UInt32]
    let sun: UInt32
    let sunPos: NSPoint
    let hills: [UInt32]
    let sea: UInt32?
}

let scenes = [
    Scene(name: "menton-harbour.jpg", sky: [0x8ED1FC, 0xFDE3A7], sun: 0xFFF4C2, sunPos: NSPoint(x: 1150, y: 760),
          hills: [0xE8A86B, 0xC9764A], sea: 0x2F86D6),
    Scene(name: "lemon-grove.jpg", sky: [0xBFE9FF, 0xFFF6D5], sun: 0xFFE066, sunPos: NSPoint(x: 400, y: 820),
          hills: [0x7CC46A, 0x3E8E41], sea: nil),
    Scene(name: "riviera-sunset.jpg", sky: [0xFF8A5B, 0xFFD27F], sun: 0xFFF1B8, sunPos: NSPoint(x: 800, y: 430),
          hills: [0x7A3E5E, 0x4B2445], sea: 0x3B4B8F),
    Scene(name: "countryside-rice-fields.jpg", sky: [0xCFE8F7, 0xF4F1DE], sun: 0xFFFFFF, sunPos: NSPoint(x: 1300, y: 880),
          hills: [0x9DC88D, 0x4D7C5A], sea: nil),
    Scene(name: "mountain-village.jpg", sky: [0x6E8FBF, 0xE6D3B3], sun: 0xFFF3D1, sunPos: NSPoint(x: 300, y: 700),
          hills: [0x5B6C8F, 0x2E3B55], sea: nil),
    Scene(name: "cinnamon-roll.jpg", sky: [0xF6D7B0, 0xFBEBD5], sun: 0xC67B3C, sunPos: NSPoint(x: 800, y: 520),
          hills: [0xE7B98A, 0xB9763F], sea: nil),
]

for s in scenes {
    let w = 1600, h = 1067
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let full = NSRect(x: 0, y: 0, width: w, height: h)
    NSGradient(colors: s.sky.map(color))!.draw(in: full, angle: -90)
    color(s.sun).setFill()
    NSBezierPath(ovalIn: NSRect(x: s.sunPos.x - 110, y: s.sunPos.y - 110, width: 220, height: 220)).fill()
    for (i, hill) in s.hills.enumerated() {
        let base = CGFloat(i == 0 ? 470 : 330)
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 0, y: 0))
        p.line(to: NSPoint(x: 0, y: base))
        var x: CGFloat = 0
        while x <= CGFloat(w) {
            let y = base + sin(x / CGFloat(180 + i * 90) + CGFloat(i)) * CGFloat(70 - i * 20)
            p.line(to: NSPoint(x: x, y: y))
            x += 20
        }
        p.line(to: NSPoint(x: CGFloat(w), y: 0))
        p.close()
        color(hill).setFill()
        p.fill()
    }
    if let sea = s.sea {
        color(sea).setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: w, height: 230)).fill()
        NSColor(white: 1, alpha: 0.35).setStroke()
        for i in 0..<6 {
            let l = NSBezierPath()
            l.move(to: NSPoint(x: 120 + i * 240, y: 60 + (i % 3) * 50))
            l.line(to: NSPoint(x: 260 + i * 240, y: 60 + (i % 3) * 50))
            l.lineWidth = 6
            l.stroke()
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])!
        .write(to: dir.appendingPathComponent(s.name))
}

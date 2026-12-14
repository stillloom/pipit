import AppKit

// Vector master in a 1024-point, top-left coordinate system.
let directory = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("Pipit.iconset")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

func rgb(_ code: Int, _ opacity: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(code >> 16) / 255, green: CGFloat(code >> 8 & 255) / 255,
            blue: CGFloat(code & 255) / 255, alpha: opacity)
}

func paint(_ shape: NSBezierPath, _ color: Int, _ opacity: CGFloat = 1) {
    rgb(color, opacity).setFill()
    shape.fill()
}

func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Int) {
    paint(NSBezierPath(ovalIn: .init(x: x - r, y: y - r, width: 2*r, height: 2*r)), color)
}

func tile(_ rect: CGRect, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}

func draw() {
    let base = tile(CGRect(x: 100, y: 100, width: 824, height: 824), 184)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 32
    shadow.shadowOffset = NSSize(width: 0, height: -18)
    shadow.shadowColor = rgb(0x1b2630, 0.32)
    shadow.set()
    paint(base, 0x203044)
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    base.addClip()
    NSGradient(colors: [rgb(0xc9ddec), rgb(0xf9dcc4)])!.draw(in: base, angle: 90)
    let ink = 0x1a1f26
    let scale = 824 * 0.6 / 24
    let wireY = 100 + 824 * 0.66
    paint(NSBezierPath(rect: .init(x: 100, y: wireY - 9, width: 824, height: 18)), ink)
    let context = NSGraphicsContext.current!.cgContext
    context.saveGState()
    context.translateBy(x: 100 + 824 * 0.52 - 12 * scale, y: wireY - 17.5 * scale)
    context.scaleBy(x: scale, y: scale)
    context.saveGState()
    context.translateBy(x: 11.2, y: 12.6)
    context.rotate(by: -28 * .pi / 180)
    paint(NSBezierPath(ovalIn: .init(x: -5.4, y: -3.7, width: 10.8, height: 7.4)), ink)
    context.restoreGState()
    func polygon(_ p: [NSPoint]) {
        let path = NSBezierPath()
        path.move(to: p[0])
        p.dropFirst().forEach { path.line(to: $0) }
        path.close()
        paint(path, ink)
    }
    polygon([.init(x: 7.4, y: 12.9), .init(x: 9.9, y: 15.6), .init(x: 4, y: 21.2), .init(x: 2.7, y: 20)])
    polygon([.init(x: 18.2, y: 7.2), .init(x: 21.8, y: 8.6), .init(x: 18.3, y: 9.9)])
    disc(15.6, 8.4, 3.1, ink)
    disc(16.6, 7.7, 0.75, 0xe1ddda)
    context.restoreGState()
    rgb(0xffffff,0.28).setStroke()
    base.lineWidth = 9
    base.stroke()
    NSGraphicsContext.restoreGraphicsState()
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let side = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.translateBy(x: 0, y: CGFloat(side))
        context.cgContext.scaleBy(x: CGFloat(side) / 1024, y: -CGFloat(side) / 1024)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        let filename = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(filename))
    }
}

// Run from the repository root with an empty .iconset output directory.
// Original fork mark, drawn separately at each pixel density.
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
func draw(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
    defer { NSGraphicsContext.restoreGraphicsState() }
    let scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                            xRadius: 188, yRadius: 188)
    func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
        NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1)
    }
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.23)
    shadow.shadowBlurRadius = 21 * scale
    shadow.shadowOffset = NSSize(width: 0, height: -13 * scale)
    shadow.set()
    rgb(57, 48, 187).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [rgb(151, 140, 255), rgb(94, 85, 238), rgb(60, 47, 183)])!
        .draw(in: tile, angle: -66)
    NSColor.white.withAlphaComponent(0.2).setStroke()
    tile.lineWidth = 4
    tile.stroke()

    let fork = NSBezierPath()
    fork.move(to: NSPoint(x: 512, y: 314))
    fork.line(to: NSPoint(x: 512, y: 398))
    for x: CGFloat in [302, 722] {
        fork.move(to: NSPoint(x: 512, y: 398))
        fork.curve(to: NSPoint(x: x, y: 658),
                   controlPoint1: NSPoint(x: 512, y: 543), controlPoint2: NSPoint(x: x, y: 490))
    }
    fork.lineWidth = pixels <= 32 ? 78 : 66
    fork.lineCapStyle = .round
    NSColor.white.setStroke()
    fork.stroke()
    func node(_ x: CGFloat, _ y: CGFloat, _ color: NSColor) {
        let r: CGFloat = pixels <= 32 ? 91 : 81
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: x-r, y: y-r, width: 2*r, height: 2*r)).fill()
    }
    node(302, 695, .white)
    node(722, 695, rgb(106, 246, 218))
    node(512, 312, .white)
    return bitmap.representation(using: .png, properties: [:])!
}
for size in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let suffix = factor == 2 ? "@2x" : ""
        let name = "icon_\(size)x\(size)\(suffix).png"
        try draw(size * factor).write(to: output.appendingPathComponent(name))
    }
}

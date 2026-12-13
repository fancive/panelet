import AppKit

let destination = URL(fileURLWithPath: CommandLine.arguments[1])
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = pt * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x: CGFloat(size)/1024, y: CGFloat(size)/1024)
        func tile(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
            NSBezierPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
        }
        let background = tile(92, 92, 840, 840, 190)
        NSGradient(starting: NSColor(srgbRed: 0.20, green: 0.12, blue: 0.65, alpha: 1),
                   ending: NSColor(srgbRed: 0.45, green: 0.53, blue: 1, alpha: 1))!.draw(in: background, angle: 68)
        NSColor.white.setFill()
        tile(206, 248, 275, 528, 58).fill()
        NSColor.white.withAlphaComponent(0.7).setFill()
        tile(533, 532, 285, 244, 58).fill()
        NSColor.white.withAlphaComponent(0.38).setFill()
        tile(533, 248, 285, 232, 58).fill()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(pt)x\(pt)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent(name))
    }
}

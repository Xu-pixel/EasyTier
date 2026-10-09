import AppKit

// Render the supplied EasyTier ring and three blue nodes at native icon sizes.
let directory = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        let background = NSBezierPath(roundedRect: NSRect(x: 40, y: 40, width: 944, height: 944), xRadius: 210, yRadius: 210)
        NSColor(red: 0.97, green: 0.98, blue: 1, alpha: 1).setFill(); background.fill()
        let ring = NSBezierPath(ovalIn: NSRect(x: 230, y: 230, width: 564, height: 564))
        ring.lineWidth = 66
        NSColor(red: 0.04, green: 0.42, blue: 1, alpha: 1).setStroke(); ring.stroke()
        let nodes: [(NSPoint, NSColor)] = [
            (NSPoint(x: 512, y: 794), NSColor(red: 0, green: 0.36, blue: 1, alpha: 1)),
            (NSPoint(x: 260, y: 360), NSColor(red: 0, green: 0.66, blue: 1, alpha: 1)),
            (NSPoint(x: 764, y: 360), NSColor(red: 0.09, green: 0.19, blue: 0.95, alpha: 1))
        ]
        for (point, color) in nodes {
            let circle = NSBezierPath(ovalIn: NSRect(x: point.x - 100, y: point.y - 100, width: 200, height: 200))
            NSColor(red: 0.97, green: 0.98, blue: 1, alpha: 1).setStroke(); circle.lineWidth = 26; circle.stroke()
            color.setFill(); circle.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let filename = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(filename))
    }
}

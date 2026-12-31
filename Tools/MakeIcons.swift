import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[1])

func render(_ pixels: Int, colored: Bool, to path: String) {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    if colored {
        NSColor.black.setFill()
        NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186).fill()
    } else {
        context.cgContext.translateBy(x: 512, y: 512)
        context.cgContext.scaleBy(x: 1.55, y: 1.55)
        context.cgContext.translateBy(x: -512, y: -512)
    }
    let ink = colored ? NSColor.white : .black
    ink.setFill()
    ink.setStroke()
    for index in 0..<3 {
        let x = 226 + CGFloat(index) * 204
        NSBezierPath(roundedRect: NSRect(x: x, y: 292, width: 164, height: index == 0 ? 230 : 130), xRadius: 46, yRadius: 46).fill()
    }
    let hop = NSBezierPath()
    hop.move(to: NSPoint(x: 716, y: 500))
    hop.curve(to: NSPoint(x: 308, y: 610), controlPoint1: NSPoint(x: 716, y: 800), controlPoint2: NSPoint(x: 380, y: 840))
    hop.lineWidth = 62
    hop.lineCapStyle = .round
    hop.stroke()
    NSGraphicsContext.restoreGraphicsState()
    try! bitmap.representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent(path))
}

for scale in [1, 2] { render(18 * scale, colored: false, to: "App/Assets.xcassets/MenuIcon.imageset/menu@\(scale)x.png") }
for size in [48, 96, 128, 256, 512] { render(size, colored: true, to: "Extension/icon-\(size).png") }
for size in [16, 19, 32, 38, 48, 72] { render(size, colored: false, to: "Extension/toolbar-\(size).png") }

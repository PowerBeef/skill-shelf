// Draws the app icon. Usage: swift make-icon.swift <output.iconset>
import AppKit

let folder = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func color(_ r: Double, _ g: Double, _ b: Double) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = Double(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: color(0.97, 0.95, 0.90), ending: color(0.88, 0.83, 0.74))!.draw(in: tile, angle: -90)
    tile.addClip()
    let books: [(x: Double, w: Double, h: Double, c: NSColor)] = [
        (232, 128, 440, color(0.13, 0.29, 0.45)), (370, 104, 500, color(0.56, 0.21, 0.19)),
        (484, 176, 462, color(0.16, 0.38, 0.30)), (670, 120, 410, color(0.58, 0.37, 0.10)),
    ]
    for book in books {
        let rect = NSRect(x: book.x, y: 290, width: book.w, height: book.h)
        book.c.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14).fill()
        color(0.98, 0.95, 0.88).withAlphaComponent(0.6).setFill()
        for y in [rect.minY + 52, rect.maxY - 64] { NSRect(x: rect.minX, y: y, width: rect.width, height: 12).fill() }
    }
    let ribbon = NSBezierPath()
    ribbon.move(to: NSPoint(x: 588, y: 782)); ribbon.line(to: NSPoint(x: 638, y: 782))
    ribbon.line(to: NSPoint(x: 638, y: 590)); ribbon.line(to: NSPoint(x: 613, y: 616))
    ribbon.line(to: NSPoint(x: 588, y: 590)); ribbon.close()
    color(0.88, 0.30, 0.16).setFill()
    ribbon.fill()
    color(0.55, 0.41, 0.28).setFill()
    NSRect(x: 100, y: 254, width: 824, height: 38).fill()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: folder.appending(path: "icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: folder.appending(path: "icon_\(size)x\(size)@2x.png"))
}

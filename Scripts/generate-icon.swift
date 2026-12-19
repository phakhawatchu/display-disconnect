import AppKit

// Original vector artwork. Coordinates use a 1024-point, bottom-left origin.
func rounded(_ rect: NSRect, _ radius: CGFloat, _ color: NSColor) {
    color.setFill()
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
}
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1)
}
func artwork(size: Int) -> NSBitmapImageRep {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    let tile = NSBezierPath(roundedRect: NSRect(x: 64, y: 64, width: 896, height: 896), xRadius: 200, yRadius: 200)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.24)
    shadow.shadowBlurRadius = 20
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.set()
    color(20, 42, 69).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: color(36, 74, 105), ending: color(14, 29, 51))!.draw(in: tile, angle: -90)

    // External monitor: a bright, continuous silhouette with an unmistakable stand.
    rounded(NSRect(x: 333, y: 374, width: 528, height: 378), 38, color(218, 244, 250))
    rounded(NSRect(x: 359, y: 420, width: 476, height: 306), 17, color(21, 161, 198))
    let screen = NSBezierPath(roundedRect: NSRect(x: 359, y: 420, width: 476, height: 306), xRadius: 17, yRadius: 17)
    NSGradient(starting: color(80, 222, 235), ending: color(15, 112, 174))!.draw(in: screen, angle: -65)
    rounded(NSRect(x: 563, y: 297, width: 68, height: 91), 9, color(218, 244, 250))
    rounded(NSRect(x: 496, y: 282, width: 202, height: 28), 14, color(218, 244, 250))

    // Laptop in front. A dark screen distinguishes the internal panel at tiny sizes.
    rounded(NSRect(x: 162, y: 250, width: 393, height: 283), 30, color(12, 28, 47))
    rounded(NSRect(x: 178, y: 266, width: 361, height: 251), 23, color(215, 228, 238))
    rounded(NSRect(x: 201, y: 291, width: 315, height: 203), 9, color(27, 52, 78))
    let base = NSBezierPath()
    base.move(to: NSPoint(x: 178, y: 270))
    base.line(to: NSPoint(x: 539, y: 270))
    base.line(to: NSPoint(x: 591, y: 220))
    base.curve(to: NSPoint(x: 560, y: 200), controlPoint1: NSPoint(x: 591, y: 207), controlPoint2: NSPoint(x: 578, y: 200))
    base.line(to: NSPoint(x: 157, y: 200))
    base.curve(to: NSPoint(x: 126, y: 220), controlPoint1: NSPoint(x: 139, y: 200), controlPoint2: NSPoint(x: 126, y: 207))
    base.close()
    color(233, 241, 247).setFill()
    base.fill()
    rounded(NSRect(x: 307, y: 246, width: 104, height: 14), 7, color(126, 153, 174))
    NSGraphicsContext.restoreGraphicsState()
    return bitmap
}
func save(_ bitmap: NSBitmapImageRep, _ path: String) throws {
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build"
let fm = FileManager.default
let iconset = output + "/AppIcon.iconset"
try fm.createDirectory(atPath: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try save(artwork(size: points), iconset + "/icon_\(points)x\(points).png")
    try save(artwork(size: points * 2), iconset + "/icon_\(points)x\(points)@2x.png")
}
try save(artwork(size: 1024), output + "/AppIcon-preview.png")
// A native-size inspection sheet: 16, 32, 64, 128 and 256 pixels, on light and dark.
let sheet = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 640, pixelsHigh: 640,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
for row in 0..<2 {
    (row == 0 ? color(240, 242, 245) : color(28, 30, 34)).setFill()
    NSRect(x: 0, y: row * 320, width: 640, height: 320).fill()
    var x = 20
    for size in [16, 32, 64, 128, 256] {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.addRepresentation(artwork(size: size))
        image.draw(in: NSRect(x: x, y: row * 320 + 32, width: size, height: size))
        x += size + 20
    }
}
NSGraphicsContext.restoreGraphicsState()
try save(sheet, output + "/AppIcon-sizes.png")

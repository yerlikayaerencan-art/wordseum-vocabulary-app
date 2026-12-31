import AppKit
// Uygulama simgesini çizer: swift Tools/make-icon.swift <klasör.iconset>
let folder = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext
    c.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    NSColor.white.setFill(); body.fill(); c.restoreGState()
    NSGradient(starting: NSColor(white: 1, alpha: 1), ending: NSColor(red: 0.91, green: 0.93, blue: 0.96, alpha: 1))!.draw(in: body, angle: -90)
    let colors: [NSColor] = [.systemRed, .systemOrange, .systemGreen, .systemTeal, .systemBlue, .systemIndigo]
    for (index, color) in colors.enumerated() {
        let arc = NSBezierPath()
        let start = 90 - CGFloat(index) * 60 - 10
        arc.appendArc(withCenter: NSPoint(x: 512, y: 512), radius: 290, startAngle: start, endAngle: start - 40, clockwise: true)
        arc.lineWidth = 62; arc.lineCapStyle = .round; color.setStroke(); arc.stroke()
    }
    let text = NSAttributedString(string: "文A", attributes: [.font: NSFont.systemFont(ofSize: 190, weight: .bold), .foregroundColor: NSColor(white: 0.13, alpha: 1), .kern: 4])
    let size = text.size()
    text.draw(at: NSPoint(x: 512 - size.width / 2, y: 512 - size.height / 2))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for size in [16, 32, 128, 256, 512] {
    try! draw(size).write(to: URL(fileURLWithPath: "\(folder)/icon_\(size)x\(size).png"))
    try! draw(size * 2).write(to: URL(fileURLWithPath: "\(folder)/icon_\(size)x\(size)@2x.png"))
}

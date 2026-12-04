// Vygeneruje Resources/AppIcon.icns:  swift scripts/make_icon.swift
import AppKit

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}

/// Kreslí do plátna 1024×1024.
func drawIcon() {
    // Podklad
    let background = rounded(100, 100, 824, 824, 185)
    NSGradient(colors: [color(34, 52, 94), color(13, 20, 41)])!.draw(in: background, angle: -90)

    // Dva panely
    func panel(x: CGFloat, rows: Int, selected: Set<Int>, dim: Bool) {
        let y: CGFloat = 372, w: CGFloat = 312, h: CGFloat = 430
        NSGraphicsContext.saveGraphicsState()
        let frame = rounded(x, y, w, h, 34)
        frame.addClip()
        (dim ? color(205, 214, 232) : color(245, 247, 252)).setFill()
        frame.fill()
        color(92, 110, 150).setFill()
        NSRect(x: x, y: y + h - 62, width: w, height: 62).fill()
        for row in 0..<rows {
            let rowY = y + h - 62 - 34 - CGFloat(row) * 62 - 28
            if selected.contains(row) {
                color(56, 132, 255).setFill()
                NSRect(x: x, y: rowY - 17, width: w, height: 62).fill()
                NSColor.white.setFill()
            } else {
                color(150, 162, 190).setFill()
            }
            let width: CGFloat = [190, 150, 220, 130, 170][row % 5]
            rounded(x + 36, rowY, width, 28, 14).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
    panel(x: 172, rows: 5, selected: [1, 2], dim: false)
    panel(x: 540, rows: 3, selected: [], dim: true)

    // Šípka z ľavého panela do pravého
    let arrow = NSBezierPath()
    let cy: CGFloat = 520
    arrow.move(to: NSPoint(x: 400, y: cy + 42))
    arrow.line(to: NSPoint(x: 610, y: cy + 42))
    arrow.line(to: NSPoint(x: 610, y: cy + 112))
    arrow.line(to: NSPoint(x: 770, y: cy))
    arrow.line(to: NSPoint(x: 610, y: cy - 112))
    arrow.line(to: NSPoint(x: 610, y: cy - 42))
    arrow.line(to: NSPoint(x: 400, y: cy - 42))
    arrow.close()
    arrow.lineJoinStyle = .round
    color(13, 20, 41).setStroke()
    arrow.lineWidth = 34
    arrow.stroke()
    NSGradient(colors: [color(255, 190, 60), color(255, 128, 20)])!.draw(in: arrow, angle: -90)

    // Nápis
    let font = NSFont.monospacedSystemFont(ofSize: 150, weight: .heavy)
    let text = NSAttributedString(string: "rsync", attributes: [
        .font: font,
        .foregroundColor: NSColor.white,
        .kern: 4,
    ])
    let size = text.size()
    text.draw(at: NSPoint(x: 512 - size.width / 2, y: 168))
}

func png(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let transform = NSAffineTransform()
    transform.scale(by: CGFloat(pixels) / 1024)
    transform.concat()
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for (name, pixels) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64),
                       ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512),
                       ("512x512", 512), ("512x512@2x", 1024)] {
    try png(pixels: pixels).write(to: iconset.appendingPathComponent("icon_\(name).png"))
}

let out = root.appendingPathComponent("Resources/AppIcon.icns")
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try tool.run()
tool.waitUntilExit()
if CommandLine.arguments.count > 1 {
    try png(pixels: 512).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
print(tool.terminationStatus == 0 ? "OK: \(out.path)" : "iconutil zlyhal")

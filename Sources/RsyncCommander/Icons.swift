import AppKit

enum Icons {
    /// Ikona do menu lišty: dva panely a šípka z ľavého do pravého. Template – farbí ju systém.
    static func statusItem() -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 16), flipped: false) { _ in
            NSColor.black.set()

            // Ľavý panel plný (zdroj), pravý obrys (cieľ).
            NSBezierPath(roundedRect: NSRect(x: 1, y: 2, width: 8, height: 12), xRadius: 2, yRadius: 2).fill()
            let target = NSBezierPath(roundedRect: NSRect(x: 13.7, y: 2.7, width: 7.6, height: 10.6), xRadius: 1.8, yRadius: 1.8)
            target.lineWidth = 1.4
            target.stroke()

            let arrow = NSBezierPath()
            arrow.move(to: NSPoint(x: 5, y: 8))
            arrow.line(to: NSPoint(x: 16.2, y: 8))
            arrow.move(to: NSPoint(x: 13.2, y: 11))
            arrow.line(to: NSPoint(x: 16.4, y: 8))
            arrow.line(to: NSPoint(x: 13.2, y: 5))
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round

            // Najprv okolo šípky vyrežeme medzeru, aby bola čitateľná aj cez panely.
            if let context = NSGraphicsContext.current {
                context.saveGraphicsState()
                context.compositingOperation = .clear
                arrow.lineWidth = 4.2
                arrow.stroke()
                context.restoreGraphicsState()
            }
            arrow.lineWidth = 1.7
            arrow.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Náhľad ikony z lišty vo veľkom, na kontrolu vzhľadu.
    static func writeStatusPreview(to path: String, scale: CGFloat = 12) {
        let icon = statusItem()
        let pixels = NSSize(width: icon.size.width * scale, height: icon.size.height * scale)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(pixels.width), pixelsHigh: Int(pixels.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = pixels
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        NSRect(origin: .zero, size: pixels).fill()
        icon.draw(in: NSRect(origin: .zero, size: pixels))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

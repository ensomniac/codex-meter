import AppKit

@main
enum Artwork {
    static func main() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        func png(_ file: String, _ size: NSSize, drawing: () -> Void) throws {
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width),
                pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            drawing()
            NSGraphicsContext.restoreGraphicsState()
            try bitmap.representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent(file))
        }
        try png("Assets/icon.png", NSSize(width: 1024, height: 1024)) {
            let tile = NSBezierPath(roundedRect: NSRect(x: 48, y: 48, width: 928, height: 928), xRadius: 205, yRadius: 205)
            let top = NSColor(srgbRed: 0.20, green: 0.27, blue: 0.33, alpha: 1)
            let bottom = NSColor(srgbRed: 0.055, green: 0.085, blue: 0.13, alpha: 1)
            NSGradient(starting: bottom, ending: top)?.draw(in: tile, angle: 90)
            let track = NSRect(x: 197, y: 435, width: 630, height: 154)
            NSColor.white.withAlphaComponent(0.18).setFill()
            NSBezierPath(roundedRect: track, xRadius: 77, yRadius: 77).fill()
            NSColor(srgbRed: 0.65, green: 0.94, blue: 0.85, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: 380, height: 154), xRadius: 77, yRadius: 77).fill()
        }
        // Sample data only, rendered by the actual menu-bar drawing function.
        let bank = try JSONDecoder().decode(ResetBank.self, from: Data(#"{"availableCount":2,"credits":[]}"#.utf8))
        let image = statusImage(remaining: 72, resetIn: "3d", bank: BankDisplay(bank, at: Date()))
        let size = NSSize(width: ceil((image.size.width + 24) * 3), height: 108)
        try png("docs/menu-bar.png", size) {
            let transform = NSAffineTransform()
            transform.scale(by: 3)
            transform.concat()
            let frame = NSRect(x: 0, y: 0, width: size.width / 3, height: size.height / 3)
            NSColor(srgbRed: 0.88, green: 0.91, blue: 0.92, alpha: 1).setFill()
            NSBezierPath(roundedRect: frame, xRadius: 9, yRadius: 9).fill()
            image.draw(at: NSPoint(x: 12, y: 8), from: .zero, operation: .sourceOver, fraction: 1)
        }
    }
}

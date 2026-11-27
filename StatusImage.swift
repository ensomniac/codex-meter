import AppKit

// Render as a single template so all three readings follow the system menu-bar contrast.
func statusImage(remaining: Int?, resetIn: String?, bank: BankDisplay) -> NSImage {
    func label(_ value: String, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat = 1) -> NSAttributedString {
        NSAttributedString(string: value, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight),
            .foregroundColor: NSColor.black.withAlphaComponent(alpha)
        ])
    }
    let clock = label(resetIn ?? "—", size: 11, weight: .medium, alpha: 0.80)
    let percent = label(remaining.map { "\($0)%" } ?? "—", size: 12, weight: .semibold)
    let balance = label(bank.count.map(String.init) ?? "—", size: 11, weight: .medium)
    let symbolConfig = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        .applying(.init(paletteColors: [.black]))
    let arrow = NSImage(systemSymbolName: "arrow.counterclockwise", accessibilityDescription: nil)?
        .withSymbolConfiguration(symbolConfig)
    let gaugeX = ceil(clock.size().width) + 6
    let gaugeWidth: CGFloat = 27
    let percentX = gaugeX + gaugeWidth + 3
    let arrowX = percentX + ceil(percent.size().width) + 6
    let balanceX = arrowX + 13
    let balanceEnd = balanceX + ceil(balance.size().width)
    let height: CGFloat = 20
    // Reserve the dot's space even when quiet, so an expiry never shifts its neighbors.
    let image = NSImage(size: NSSize(width: balanceEnd + 4, height: height), flipped: false) { _ in
        func draw(_ text: NSAttributedString, at x: CGFloat) {
            text.draw(at: NSPoint(x: x, y: ((height - text.size().height) / 2).rounded()))
        }
        draw(clock, at: 0)
        let bounds = NSRect(x: gaugeX, y: 6.5, width: gaugeWidth, height: 7)
        NSColor.black.withAlphaComponent(0.26).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 3.5, yRadius: 3.5).fill()
        if let remaining, remaining > 0 {
            var fill = bounds
            fill.size.width *= CGFloat(remaining) / 100
            NSColor.black.setFill()
            NSBezierPath(roundedRect: fill, xRadius: min(3.5, fill.width / 2), yRadius: 3.5).fill()
        }
        draw(percent, at: percentX)
        if let arrow {
            let size = arrow.size
            let scale = min(11 / size.width, 12 / size.height)
            let symbolSize = NSSize(width: size.width * scale, height: size.height * scale)
            let rect = NSRect(x: arrowX, y: (height - symbolSize.height) / 2,
                              width: symbolSize.width, height: symbolSize.height)
            arrow.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 0.80)
        }
        draw(balance, at: balanceX)
        if bank.expiringCount > 0 {
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: balanceEnd + 0.5, y: 14, width: 3.5, height: 3.5)).fill()
        }
        return true
    }
    image.isTemplate = true
    return image
}

import AppKit

@MainActor enum FloatingToolbarLayout {
    static let size = CGSize(width: 626, height: 48)
    private static let badgeClearance: CGFloat = 32
    private static let paletteHeight: CGFloat = 32
    private static let paletteGap: CGFloat = 7
    private static let groups: [[ToolbarAction]] = [
        [.rectangle, .arrow, .pen, .text, .mosaic], [.scrollCapture, .ocr, .pin],
        [.undo, .savePNG], [.close, .copyImage],
    ]

    static func position(in bounds: CGRect, selection: CGRect, dragged: CGPoint?) -> CGRect {
        let width = min(size.width, bounds.width - 12)
        let below = selection.minY - size.height - 12
        let above = selection.maxY + badgeClearance
        let topLimit = bounds.maxY - size.height - 6
        let reserve = paletteHeight + paletteGap
        // Keep the bar still when a drawing tool reveals its palette.
        let y: CGFloat
        if below >= 6 + reserve {
            y = below
        } else if above + reserve <= topLimit {
            y = above
        } else if below >= 6 {
            y = below
        } else {
            y = above <= topLimit ? above : selection.minY + 14
        }
        let origin = dragged ?? CGPoint(x: selection.maxX - width, y: y)
        return CGRect(
            x: min(max(bounds.minX + 6, origin.x), bounds.maxX - width - 6),
            y: min(max(bounds.minY + 6, origin.y), topLimit),
            width: width,
            height: size.height
        )
    }

    static func palette(in bounds: CGRect, by bar: CGRect, selection: CGRect, width: CGFloat)
        -> CGRect
    {
        let safe = bounds.insetBy(dx: 6, dy: 6)
        let x = min(bar.minX + 10, safe.maxX - width)
        let below = bar.minY - paletteGap - paletteHeight
        let above = bar.maxY + paletteGap
        let adjacent = bar.minY >= selection.maxY ? [above, below] : [below, above]
        let candidates =
            adjacent + [selection.maxY + badgeClearance, selection.minY - 12 - paletteHeight]
        let frames = candidates.map { CGRect(x: x, y: $0, width: width, height: paletteHeight) }
            .filter { safe.contains($0) && !$0.intersects(bar) }
        let protected = selection.union(
            CGRect(x: selection.minX, y: selection.maxY, width: selection.width, height: 27)
        )
        return frames.first { !$0.intersects(protected) } ?? frames.first
            ?? CGRect(x: x, y: safe.minY, width: width, height: paletteHeight)
    }

    static func style(_ view: NSView) {
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.98).cgColor
        view.layer?.cornerRadius = 13
        view.shadow = NSShadow()
        view.layer?.shadowColor = NSColor.black.cgColor
        view.layer?.shadowOpacity = 0.23
        view.layer?.shadowRadius = 10
        view.layer?.shadowOffset = CGSize(width: 0, height: -3)
    }

    static func layout(_ buttons: [ToolbarAction: NSButton], more: NSButton, bounds: CGRect) {
        for button in buttons.values { button.isHidden = true }
        var x: CGFloat = 24
        for (index, group) in groups.enumerated() {
            if index == 3 {
                more.frame = CGRect(x: x, y: 7, width: 34, height: 34)
                x += 46
            }
            for action in group {
                guard let button = buttons[action] else { continue }
                let wide = action == .scrollCapture || action == .copyImage
                let width: CGFloat = wide ? (action == .copyImage ? 78 : 86) : 34
                if index < 3 && x + width > bounds.width - 166 { continue }
                button.frame = CGRect(x: x, y: 7, width: width, height: 34)
                if wide {
                    if action == .scrollCapture { button.title = " 长截图" }
                    button.imagePosition = .imageLeading
                }
                button.isHidden = false
                x += width + 2
            }
            x += index == 2 ? 0 : 12
        }
        more.isHidden = false
    }
}

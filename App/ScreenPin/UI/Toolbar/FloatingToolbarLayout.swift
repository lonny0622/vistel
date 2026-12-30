import AppKit

@MainActor enum FloatingToolbarLayout {
    static let size = CGSize(width: 710, height: 40)
    private static let badgeClearance: CGFloat = 32
    private static let paletteHeight: CGFloat = 38
    private static let paletteGap: CGFloat = 8
    private static let groups: [[ToolbarAction]] = [
        [.select, .rectangle, .ellipse, .line, .arrow],
        [.pen, .highlighter, .text, .number, .mosaic, .crop], [.scrollCapture, .ocr, .pin],
        [.undo, .redo, .savePNG], [.close, .copyImage],
    ]
    private static let priority: [ToolbarAction] = [
        .copyImage, .close, .text, .mosaic, .arrow, .rectangle, .scrollCapture, .pen, .pin, .ocr,
        .undo, .savePNG, .ellipse, .highlighter, .number, .crop, .line, .redo, .select,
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
        let width = min(width, safe.width)
        let x = min(bar.minX, safe.maxX - width)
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
        view.appearance = NSAppearance(named: .aqua)
        DesignTheme.surface(
            view,
            radius: view is ToolOptionsView ? 13 : 14,
            fill: DesignTheme.color(0xf5faff, 0.94)
        )
        view.shadow = NSShadow()
        view.layer?.shadowColor = NSColor.black.cgColor
        view.layer?.shadowOpacity = 0.23
        view.layer?.shadowRadius = 10
        view.layer?.shadowOffset = CGSize(width: 0, height: -3)
    }

    static func layout(
        _ buttons: [ToolbarAction: NSButton],
        more: NSButton,
        bounds: CGRect,
        selected: ToolbarAction
    ) -> [CGFloat] {
        for button in buttons.values { button.isHidden = true }
        let divided = bounds.width >= 468
        let divider: CGFloat = bounds.width <= 680 ? 7 : 11
        let reserve: CGFloat = divided ? 4 * divider : 0
        let count = max(2, Int((bounds.width - 26 - reserve) / 32) - 1)
        var shown = Array(priority.prefix(count))
        if selected != .select, priority.contains(selected), !shown.contains(selected), count > 2 {
            shown[shown.count - 1] = selected
        }
        var x: CGFloat = 23
        var lines: [CGFloat] = []
        for (index, group) in groups.enumerated() {
            let row = group.filter { shown.contains($0) }
            guard !row.isEmpty || index == 3 else { continue }
            if divided && x > 23 {
                lines.append(x + (divider - 3) / 2)
                x += divider
            }
            for action in row {
                buttons[action]?.frame = CGRect(x: x, y: 5, width: 30, height: 30)
                buttons[action]?.isHidden = false
                x += 32
            }
            if index == 3 {
                more.frame = CGRect(x: x, y: 5, width: 30, height: 30)
                x += 32
            }
        }
        more.isHidden = false
        return lines
    }
}

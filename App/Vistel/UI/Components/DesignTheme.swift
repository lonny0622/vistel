import AppKit

@MainActor enum DesignTheme {
    static let ink = color(0x101b2c)
    static let muted = color(0x46536a)
    static let blue = color(0x0066df)
    static let line = color(0x152746, 0.125)
    static let glass = color(0xf4f8ff, 0.81)
    static let fast = 0.16
    static let slow = 0.26
    static let palette = [0xff3b30, 0xffbf00, 0x13b66a, 0x007aff, 0xffffff, 0x131820]

    static func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat(rgb >> 16) / 255,
            green: CGFloat(rgb >> 8 & 255) / 255,
            blue: CGFloat(rgb & 255) / 255,
            alpha: alpha
        )
    }

    static func label(
        _ title: String,
        size: CGFloat,
        weight: NSFont.Weight = .regular,
        color: NSColor = ink
    ) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
        return label
    }

    static func surface(_ view: NSView, radius: CGFloat, fill: NSColor) {
        view.wantsLayer = true
        view.layer?.backgroundColor = fill.cgColor
        view.layer?.cornerRadius = radius
        view.layer?.borderWidth = 1
        view.layer?.borderColor = NSColor.white.withAlphaComponent(0.68).cgColor
    }

    static func panel(_ window: NSWindow, content: NSView, radius: CGFloat) {
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.appearance = NSAppearance(named: .aqua)
        let glass = NSVisualEffectView(frame: content.bounds)
        glass.material = .underWindowBackground
        glass.state = .active
        glass.blendingMode = .behindWindow
        glass.wantsLayer = true
        glass.layer?.cornerRadius = radius
        glass.layer?.masksToBounds = true
        content.autoresizingMask = [.width, .height]
        glass.addSubview(content)
        window.contentView = glass
    }

    static func appear(_ window: NSWindow, duration: Double = fast) {
        let animate =
            !window.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        window.alphaValue = animate ? 0 : 1
        window.makeKeyAndOrderFront(nil)
        if animate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                window.animator().alphaValue = 1
            }
        }
    }
    static let artwork: NSImage? = {
        Bundle.main.url(forResource: "VistelArtwork", withExtension: "png").flatMap {
            NSImage(contentsOf: $0)
        }
    }()
}

/// The handoff's Lucide 1.96.0 paths and license ship together.
@MainActor enum Lucide {
    static let glyphs: [String: String] = {
        guard let url = Bundle.main.url(forResource: "Lucide", withExtension: "json") else {
            return [:]
        }
        do {
            return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
        } catch {
            assertionFailure("Unreadable Lucide resources")
            return [:]
        }
    }()
    private static var cache: [String: NSImage] = [:]
    static func icon(_ name: String, size: CGFloat = 17) -> NSImage? {
        let key = "\(name)-\(size)"
        if let cached = cache[key] { return cached }
        guard let paths = glyphs[name] else { return nil }
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="\(size)" height="\(size)" viewBox="0 0 24 24"
              fill="none" stroke="black" stroke-width="\(size == 22 ? 2.1 : 1.85)" stroke-linecap="round"
              stroke-linejoin="round">\(paths.replacingOccurrences(of: "currentColor", with: "black"))</svg>
            """
        guard let image = NSImage(data: Data(svg.utf8)) else { return nil }
        image.size = NSSize(width: size, height: size)
        image.isTemplate = true
        cache[key] = image
        return image
    }

    static func view(_ name: String, size: CGFloat, tint: NSColor = DesignTheme.blue) -> NSImageView
    {
        let view = NSImageView()
        view.image = icon(name, size: size)
        view.contentTintColor = tint
        view.setAccessibilityElement(false)
        return view
    }
}

@MainActor final class GlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    var onPaste: (() -> Void)?
    var onSettings: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command {
            switch event.charactersIgnoringModifiers {
            case "," where onSettings != nil: onSettings?()
            case "v" where onPaste != nil: onPaste?()
            case "w", "h": orderOut(nil)
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

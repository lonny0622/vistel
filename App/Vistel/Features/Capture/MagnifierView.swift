import AppKit

@MainActor enum MagnifierView {
    static func draw(sampleOf image: CGImage, at pointer: CGPoint, in bounds: CGRect) {
        guard bounds.contains(pointer), bounds.width > 0, bounds.height > 0 else { return }
        let input = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let center = CGPoint(
            x: floor(pointer.x / bounds.width * input.width),
            y: floor(pointer.y / bounds.height * input.height)
        )
        let region = CGRect(x: center.x - 8, y: center.y - 8, width: 17, height: 17).intersection(
            input
        )
        guard let sample = image.cropping(to: region) else { return }
        let side: CGFloat = 85
        let preview = CGRect(
            x: min(pointer.x + 18, bounds.maxX - side),
            y: min(pointer.y + 18, bounds.maxY - side),
            width: side,
            height: side
        )
        let context = NSGraphicsContext.current
        let interpolation = context?.imageInterpolation
        context?.imageInterpolation = .none
        NSImage(cgImage: sample, size: region.size).draw(
            in: preview,
            from: .zero,
            operation: .copy,
            fraction: 1,
            respectFlipped: true,
            hints: nil
        )
        if let interpolation { context?.imageInterpolation = interpolation }
        NSColor.white.setStroke()
        let border = NSBezierPath(rect: preview)
        border.lineWidth = 2
        border.stroke()
    }
}

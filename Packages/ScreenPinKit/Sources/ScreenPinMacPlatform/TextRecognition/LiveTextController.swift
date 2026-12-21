import AppKit
import VisionKit

/// Keeps VisionKit's analysis and overlay together on the main actor.
@MainActor public final class LiveTextController: NSObject, ImageAnalysisOverlayViewDelegate {
    private let overlay = ImageAnalysisOverlayView(frame: .zero)
    private var imageFrame = CGRect.zero
    public var contents: CGRect { overlay.contentsRect }
    public var supplementalHidden: Bool { overlay.isSupplementaryInterfaceHidden }
    public var selectedText: String { overlay.selectedText }

    public init?(result: LiveTextResult, host: NSView) {
        guard let native = result.native else { return nil }
        super.init()
        overlay.delegate = self
        overlay.preferredInteractionTypes = [.textSelection]
        overlay.isSupplementaryInterfaceHidden = true
        host.addSubview(overlay)
        update(imageFrame: host.bounds)
        overlay.analysis = native
    }

    public func update(imageFrame: CGRect) {
        guard let host = overlay.superview else { return }
        self.imageFrame = imageFrame
        overlay.frame = host.bounds
        overlay.setContentsRectNeedsUpdate()
    }

    public func contentsRect(for overlayView: ImageAnalysisOverlayView) -> CGRect {
        guard let host = overlayView.superview, !overlayView.bounds.isEmpty else { return .zero }
        let rect = overlayView.convert(imageFrame, from: host)
        let bounds = overlayView.bounds
        return CGRect(
            x: (rect.minX - bounds.minX) / bounds.width,
            y: (rect.minY - bounds.minY) / bounds.height,
            width: rect.width / bounds.width,
            height: rect.height / bounds.height
        )
    }

    public func hasText(at point: CGPoint) -> Bool {
        // VisionKit hit testing uses a top-left origin, even on an unflipped NSView.
        var local = overlay.convert(point, from: overlay.superview)
        if !overlay.isFlipped { local.y = overlay.bounds.maxY - (local.y - overlay.bounds.minY) }
        return overlay.hasText(at: local)
    }

    public var updateMenu: ((NSMenu) -> NSMenu)?

    public func overlayView(
        _ overlayView: ImageAnalysisOverlayView,
        updatedMenuFor menu: NSMenu,
        for event: NSEvent,
        at point: CGPoint
    ) -> NSMenu { updateMenu?(menu) ?? menu }

    public func selectAllText() {
        guard !overlay.text.isEmpty else { return }
        let value = overlay.text
        overlay.selectedRanges = [value.startIndex..<value.endIndex]
    }

    public func clearSelection() { overlay.selectedRanges = [] }

    public func clear() {
        updateMenu = nil
        overlay.selectedRanges = []
        overlay.analysis = nil
        overlay.delegate = nil
        overlay.removeFromSuperview()
    }
}

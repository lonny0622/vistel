import AppKit
import VisionKit

/// Keeps VisionKit's analysis and overlay together on the main actor.
@MainActor public final class LiveTextController: NSObject, ImageAnalysisOverlayViewDelegate {
    /// Only a detached, empty view may be handed to another document.
    @MainActor public final class ReuseSlot {
        private var idle: ImageAnalysisOverlayView?
        private var expiry: Task<Void, Never>?

        public init() {}

        fileprivate func take() -> ImageAnalysisOverlayView? {
            expiry?.cancel()
            expiry = nil
            defer { idle = nil }
            guard let idle, isEmpty(idle) else { return nil }
            return idle
        }

        fileprivate func store(_ view: ImageAnalysisOverlayView) {
            guard idle == nil, isEmpty(view) else { return }
            view.frame = .zero
            idle = view
            expiry = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                guard !Task.isCancelled else { return }
                self?.idle = nil
            }
        }

        private func isEmpty(_ view: ImageAnalysisOverlayView) -> Bool {
            // VisionKit may leave a zero-length caret after deselecting all text.
            view.superview == nil && view.window == nil && view.delegate == nil
                && view.analysis == nil && view.text.isEmpty
                && view.selectedRanges.allSatisfy { $0.isEmpty } && view.selectedText.isEmpty
        }
    }

    private var overlay: ImageAnalysisOverlayView?
    private weak var slot: ReuseSlot?
    private var imageFrame = CGRect.zero
    public var contents: CGRect { overlay?.contentsRect ?? .zero }
    public var supplementalHidden: Bool { overlay?.isSupplementaryInterfaceHidden ?? true }
    public var selectedText: String { overlay?.selectedText ?? "" }

    public init?(result: LiveTextResult, host: NSView, slot: ReuseSlot? = nil) {
        guard let native = result.native else { return nil }
        let overlay = slot?.take() ?? ImageAnalysisOverlayView(frame: .zero)
        self.overlay = overlay
        self.slot = slot
        super.init()
        overlay.delegate = self
        overlay.preferredInteractionTypes = [.textSelection]
        overlay.isSupplementaryInterfaceHidden = true
        host.addSubview(overlay)
        update(imageFrame: host.bounds)
        overlay.analysis = native
    }

    public func update(imageFrame: CGRect) {
        guard let overlay, let host = overlay.superview else { return }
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
        guard let overlay else { return false }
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
        guard let overlay, !overlay.text.isEmpty else { return }
        let value = overlay.text
        overlay.selectedRanges = [value.startIndex..<value.endIndex]
    }

    public func clearSelection() { overlay?.selectedRanges = [] }

    public func clear() {
        updateMenu = nil
        guard let overlay else { return }
        self.overlay = nil
        overlay.selectedRanges = []
        overlay.analysis = nil
        overlay.delegate = nil
        overlay.removeFromSuperview()
        slot?.store(overlay)
    }
}

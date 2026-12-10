// Compile-only research. This file is never launched and has no entry point.
import AppKit
import ApplicationServices
import Carbon
import ImageIO
import ScreenCaptureKit
import VisionKit

@MainActor func compileCaptureAPIs(
    display: SCDisplay,
    window: SCWindow,
    output: any SCStreamOutput,
    selfApplication: SCRunningApplication
) async throws {
    let content = try await SCShareableContent.excludingDesktopWindows(
        false,
        onScreenWindowsOnly: true
    )
    _ = content.displays
    let filter = SCContentFilter(
        display: display,
        excludingApplications: [selfApplication],
        exceptingWindows: []
    )
    let windowFilter = SCContentFilter(desktopIndependentWindow: window)
    _ = windowFilter
    let config = SCStreamConfiguration()
    config.width = max(1, Int(ceil(filter.contentRect.width * CGFloat(filter.pointPixelScale))))
    config.height = max(1, Int(ceil(filter.contentRect.height * CGFloat(filter.pointPixelScale))))
    _ = SCFrameStatus.idle
    config.showsCursor = false
    config.ignoreShadowsSingleWindow = true
    _ = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    let stream = SCStream(filter: filter, configuration: config, delegate: nil)
    try stream.addStreamOutput(
        output,
        type: .screen,
        sampleHandlerQueue: DispatchQueue(label: "probe.frames")
    )
    try await stream.startCapture()
    try await stream.stopCapture()

}

@MainActor func compileTextSelectionAPIs(image: CGImage) async throws {
    _ = ImageAnalyzer.isSupported
    let analyzer = ImageAnalyzer()
    let analysis = try await analyzer.analyze(
        image,
        orientation: .up,
        configuration: .init([.text])
    )
    let delegate = ProbeOverlayDelegate()
    let overlay = ImageAnalysisOverlayView(frame: .zero)
    overlay.delegate = delegate
    overlay.setContentsRectNeedsUpdate()
    overlay.preferredInteractionTypes = .textSelection
    overlay.isSupplementaryInterfaceHidden = true
    overlay.analysis = analysis
    _ = overlay.selectedText
    _ = overlay.hasText(at: .zero)
    let text = overlay.text
    overlay.selectedRanges = [text.startIndex..<text.endIndex]
    overlay.resetSelection()
    _ = NSCursor.iBeam

}

@MainActor func compileTargetedInputAPIs(pid: pid_t) {
    _ = CGPreflightScreenCaptureAccess()
    _ = AXIsProcessTrusted()
    let event = CGEvent(
        scrollWheelEvent2Source: nil,
        units: .pixel,
        wheelCount: 1,
        wheel1: -120,
        wheel2: 0,
        wheel3: 0
    )
    event?.location = CGPoint(x: 100, y: 100)
    event?.postToPid(pid)
}

@MainActor func compileHotkeyAPIs() {
    var reference: EventHotKeyRef?
    let hotkeyID = EventHotKeyID(signature: 0x5350_494e, id: 1)
    _ = RegisterEventHotKey(122, 0, hotkeyID, GetApplicationEventTarget(), 0, &reference)
    if let reference { _ = UnregisterEventHotKey(reference) }
}

@MainActor final class ProbeOverlayDelegate: NSObject, ImageAnalysisOverlayViewDelegate {
    var normalizedImageRect = CGRect(x: 0, y: 0, width: 1, height: 1)

    func contentsRect(for overlayView: ImageAnalysisOverlayView) -> CGRect { normalizedImageRect }
}

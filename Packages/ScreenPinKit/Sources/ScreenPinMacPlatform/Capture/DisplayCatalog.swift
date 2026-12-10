import AppKit
import ScreenPinCore

@MainActor final class DisplayCatalog {
    private struct DisplayGeometry: Equatable {
        let frame: CGRect
        let backingScale: CGFloat
    }

    private var previous: [DisplayID: DisplayGeometry] = [:]
    private var epoch: UInt64 = 0

    func space(for display: DisplayID) throws(ScreenPinError) -> CaptureSpace {
        let displays = currentDisplays()
        if displays != previous {
            guard epoch < UInt64.max else {
                throw ScreenPinError(.displayChanged, operation: "displayEpoch")
            }
            epoch += 1
            previous = displays
        }
        guard let geometry = displays[display] else {
            throw ScreenPinError(.displayChanged, operation: "displayLookup", retryable: true)
        }
        let frame = geometry.frame
        let screen = try ScreenRect(
            x: frame.minX,
            y: frame.minY,
            width: frame.width,
            height: frame.height
        )
        let width = Int(exactly: (frame.width * geometry.backingScale).rounded(.up))
        let height = Int(exactly: (frame.height * geometry.backingScale).rounded(.up))
        guard let width, let height else {
            throw ScreenPinError(.invalidInput, operation: "displayPixelSize")
        }
        let pixels = try PixelSize(width: width, height: height)
        return CaptureSpace(
            displayID: display,
            epoch: epoch,
            appKitFrame: screen,
            pixelSize: pixels
        )
    }

    private func currentDisplays() -> [DisplayID: DisplayGeometry] {
        var displays: [DisplayID: DisplayGeometry] = [:]
        for screen in NSScreen.screens {
            guard
                let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                    as? NSNumber
            else { continue }
            displays[DisplayID(rawValue: number.uint32Value)] = DisplayGeometry(
                frame: screen.frame,
                backingScale: screen.backingScaleFactor
            )
        }
        return displays
    }
}

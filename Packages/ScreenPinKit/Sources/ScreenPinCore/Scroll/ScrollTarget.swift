import Foundation

public struct ScrollTargetToken: Hashable, Sendable {
    public let rawValue = UUID()
    public init() {}
}

/// Top-left origin in points relative to the selected display.
public struct LogicalPoint: Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) throws(ScreenPinError) {
        guard x.isFinite, y.isFinite, x >= 0, y >= 0 else {
            throw ScreenPinError(.invalidInput, operation: "scrollAnchor")
        }
        self.x = x
        self.y = y
    }
}

public enum ScrollDriver: Equatable, Sendable { case accessibility, directedEvent, chromeWheel }

public struct ScrollTarget: Equatable, Sendable {
    public let id = ScrollTargetToken()
    public let window: WindowDescriptor
    public let region: CaptureRegion
    public let anchor: LogicalPoint
    public let driver: ScrollDriver

    public init(
        window: WindowDescriptor,
        region: CaptureRegion,
        anchor: LogicalPoint,
        driver: ScrollDriver
    ) {
        self.window = window
        self.region = region
        self.anchor = anchor
        self.driver = driver
    }
}

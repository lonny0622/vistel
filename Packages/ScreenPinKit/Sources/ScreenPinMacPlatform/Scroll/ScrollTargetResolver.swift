import ApplicationServices
import Foundation
import ScreenPinApplication
import ScreenPinCore

typealias ScrollDelivery = @MainActor () -> Bool

@MainActor struct ScrollObservation {
    let window: WindowDescriptor
    let point: CGPoint
    let workspace: UUID
    let focus: ScrollFocus

    var chrome: ChromeWheelDriver?
    var chromePage: AXUIElement?
    var bundleIdentifier: String?

    var driver: ScrollDriver {
        if chrome != nil { return .chromeWheel }
        return focus.control == nil ? .directedEvent : .accessibility
    }

    func matches(_ fresh: Self) -> Bool {
        guard driver == fresh.driver, bundleIdentifier == fresh.bundleIdentifier else {
            return false
        }
        switch (chromePage, fresh.chromePage) {
        case (nil, nil): break
        case (let page?, let next?) where CFEqual(page, next): break
        default: return false
        }
        if let chrome, let other = fresh.chrome, !chrome.matches(other) { return false }
        return window.matchesTarget(fresh.window) && point == fresh.point
            && workspace == fresh.workspace && focus.matches(fresh.focus)
    }
}

@MainActor protocol ScrollDesktop: AnyObject {
    var trusted: Bool { get }
    var chromeWheelEnabled: Bool { get set }
    func observe(_ region: CaptureRegion) throws(ScreenPinError) -> ScrollObservation?
    func prepare(_ observation: ScrollObservation, distance: Double) -> ScrollDelivery?
    func isCurrent(_ observation: ScrollObservation) -> Bool
}

/// A resolver owns the live bindings. No AX reference crosses the platform boundary.
@MainActor public final class ScrollTargetResolver: ScrollPort {
    private struct Binding {
        let target: ScrollTarget
        let observation: ScrollObservation
    }
    private var bindings: [SessionToken: Binding] = [:]
    public var expectedWindow: WindowDescriptor?
    private let desktop: any ScrollDesktop

    public var chromeWheelEnabled: Bool {
        get { desktop.chromeWheelEnabled }
        set { desktop.chromeWheelEnabled = newValue }
    }

    public init(capture: ScreenCaptureService) {
        desktop = ForegroundTargetValidator(capture: capture)
    }

    init(desktop: any ScrollDesktop) { self.desktop = desktop }

    public func resolveScrollTarget(for region: CaptureRegion, token: SessionToken)
        async throws(ScreenPinError) -> ScrollTarget?
    {
        try requireActive()
        bindings[token] = nil
        guard desktop.trusted, let observation = try desktop.observe(region),
            expectedWindow?.matchesTarget(observation.window) != false,
            desktop.isCurrent(observation)
        else { return nil }
        let rect = ScreenCoordinateMapper.sourceRect(for: region)
        let display = CGDisplayBounds(region.space.displayID.rawValue)
        let anchor = try LogicalPoint(
            x: observation.chrome.map { $0.point.x - display.minX } ?? rect.midX,
            y: observation.chrome.map { $0.point.y - display.minY } ?? rect.midY
        )
        let target = ScrollTarget(
            window: observation.window,
            region: region,
            anchor: anchor,
            driver: observation.driver
        )
        try requireActive()
        bindings[token] = Binding(target: target, observation: observation)
        return target
    }

    public func position(of target: ScrollTarget, token: SessionToken) throws(ScreenPinError)
        -> ScrollPosition
    {
        try requireActive()
        guard let binding = bindings[token], binding.target == target, desktop.trusted,
            let fresh = try desktop.observe(target.region), binding.observation.matches(fresh)
        else { throw lost() }
        let value: ScrollPosition =
            fresh.chrome == nil ? AXScrollDriver.position(fresh.focus.control) : .unknown
        guard desktop.isCurrent(fresh) else { throw lost() }
        return value
    }

    public func releaseTarget(_ id: ScrollTargetToken) async {
        if let key = bindings.first(where: { $0.value.target.id == id })?.key {
            bindings[key] = nil
        }
    }

    public func scrollOnce(target: ScrollTarget, distance: Double, token: SessionToken)
        async throws(ScreenPinError)
    {
        try requireActive()
        let height = ScreenCoordinateMapper.sourceRect(for: target.region).height
        guard distance > 0, distance <= height * 0.5, distance.isFinite else {
            throw ScreenPinError(.invalidInput, operation: "scrollDistance")
        }
        guard let binding = bindings[token], binding.target == target else { throw lost() }
        do throws(ScreenPinError) { try deliver(binding, distance: distance) } catch {
            bindings[token] = nil
            throw error
        }
    }

    private func deliver(_ binding: Binding, distance: Double) throws(ScreenPinError) {
        guard desktop.trusted else { throw unavailable() }
        guard let current = try desktop.observe(binding.target.region),
            binding.observation.matches(current)
        else { throw lost() }
        guard let action = desktop.prepare(current, distance: distance) else { throw unavailable() }
        guard desktop.isCurrent(current) else { throw lost() }
        try requireActive()
        guard action() else { throw unavailable() }
    }

    private func requireActive() throws(ScreenPinError) {
        if Task.isCancelled { throw ScreenPinError(.cancelled, operation: "scrollDelivery") }
    }

    private func unavailable() -> ScreenPinError {
        ScreenPinError(.unsupported, operation: "scrollDriver")
    }
    private func lost() -> ScreenPinError { ScreenPinError(.targetLost, operation: "scrollTarget") }
}

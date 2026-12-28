import ApplicationServices
import Foundation
import ScreenPinCore
import Testing

@testable import ScreenPinMacPlatform

@MainActor private final class TargetDesktop: ScrollDesktop {
    var chromeWheelEnabled = false
    var trusted = true
    var current = true
    var successful = true
    var cancelAtValidation = false
    var deliveries: [ScrollDriver] = []
    var observations = 0
    var pid: Int32 = 1701
    var number: UInt32 = 112
    var origin: Double = -400
    var workspace = UUID()
    var control: AXUIElement?
    var displayed = true
    var validSpace = true
    let token: SessionToken
    let region: CaptureRegion
    let focus = AXUIElementCreateApplication(1701)

    init() throws {
        token = try SessionToken(id: SessionID(), generation: 1)
        let space = CaptureSpace(
            displayID: DisplayID(rawValue: 33),
            epoch: 1,
            appKitFrame: try ScreenRect(x: -400, y: 100, width: 400, height: 300),
            pixelSize: try PixelSize(width: 800, height: 600)
        )
        region = try CaptureRegion(
            space: space,
            pixels: PixelRect(x: 20, y: 40, width: 400, height: 240)
        )
    }

    func observe(_ region: CaptureRegion) throws(ScreenPinError) -> ScrollObservation? {
        observations += 1
        guard validSpace else { throw ScreenPinError(.displayChanged, operation: "display") }
        guard displayed else { return nil }
        let window = WindowDescriptor(
            id: SystemWindowID(rawValue: number),
            pid: pid,
            bounds: try ScreenRect(x: origin, y: 100, width: 400, height: 300),
            region: region,
            title: nil,
            ownerName: "Fixture"
        )
        return ScrollObservation(
            window: window,
            point: CGPoint(x: -290, y: 80),
            workspace: workspace,
            focus: ScrollFocus(window: focus, control: control)
        )
    }

    func isCurrent(_ observation: ScrollObservation) -> Bool {
        if cancelAtValidation { withUnsafeCurrentTask { $0?.cancel() } }
        return current
    }

    func prepare(_ observation: ScrollObservation, distance: Double) -> ScrollDelivery? {
        {
            self.deliveries.append(observation.driver)
            return self.successful
        }
    }

    func resolve(_ resolver: ScrollTargetResolver) async throws -> ScrollTarget {
        let result = try await resolver.resolveScrollTarget(for: region, token: token)
        return try #require(result)
    }
}

@MainActor @Test func scrollTargetUntrustedDoesNotInspectOrPost() async throws {
    let desktop = try TargetDesktop()
    let resolver = ScrollTargetResolver(desktop: desktop)
    desktop.trusted = false
    let unavailable = try await resolver.resolveScrollTarget(
        for: desktop.region,
        token: desktop.token
    )
    #expect(unavailable == nil && desktop.observations == 0)
    desktop.trusted = true
    let target = try await desktop.resolve(resolver)
    desktop.trusted = false
    let mode = try await resolver.attemptScroll(target: target, distance: 42, token: desktop.token)
    #expect(mode == .manual && desktop.observations == 1)
    #expect(desktop.deliveries.isEmpty)
}

@MainActor @Test func scrollTargetRejectsChangedOrHiddenWindowBeforeDelivery() async throws {
    let desktop = try TargetDesktop()
    let resolver = ScrollTargetResolver(desktop: desktop)
    let mutations: [() -> Void] = [
        { desktop.pid += 1 }, { desktop.number += 1 }, { desktop.origin += 1 },
        { desktop.workspace = UUID() }, { desktop.control = desktop.focus },
        { desktop.control = AXUIElementCreateApplication(1702) }, { desktop.current = false },
        { desktop.displayed = false },
    ]
    for mutate in mutations {
        desktop.current = true
        let target = try await desktop.resolve(resolver)
        mutate()
        let failure = await #expect(throws: ScreenPinError.self) {
            try await resolver.attemptScroll(target: target, distance: 60, token: desktop.token)
        }
        #expect(failure?.code == .targetLost)
    }
    #expect(desktop.deliveries.isEmpty)
}

@MainActor @Test func scrollTargetDisallowsStaleRegistryAndForeignSession() async throws {
    let desktop = try TargetDesktop()
    let resolver = ScrollTargetResolver(desktop: desktop)
    let old = try await desktop.resolve(resolver)
    let target = try await desktop.resolve(resolver)
    let foreign = try SessionToken(id: desktop.token.id, generation: 2)
    await resolver.releaseTarget(old.id)
    for (value, token) in [(old, desktop.token), (target, foreign)] {
        let failure = await #expect(throws: ScreenPinError.self) {
            try await resolver.scrollOnce(target: value, distance: 1, token: token)
        }
        #expect(failure?.code == .targetLost)
    }
    await resolver.releaseTarget(target.id)
    let failure = await #expect(throws: ScreenPinError.self) {
        try await resolver.scrollOnce(target: target, distance: 60, token: desktop.token)
    }
    #expect(failure?.code == .targetLost)
    #expect(desktop.deliveries.isEmpty)
}

@MainActor @Test func scrollTargetHonorsPointDistancesAndDisplayEpoch() async throws {
    let desktop = try TargetDesktop()
    let resolver = ScrollTargetResolver(desktop: desktop)
    let target = try await desktop.resolve(resolver)
    #expect(target.anchor.x == 110 && target.anchor.y == 80)
    for distance in [0, -2, 60.01, Double.nan, Double.infinity] {
        let failure = await #expect(throws: ScreenPinError.self) {
            try await resolver.scrollOnce(target: target, distance: distance, token: desktop.token)
        }
        #expect(failure?.code == .invalidInput)
    }
    try await resolver.scrollOnce(target: target, distance: 60, token: desktop.token)
    desktop.validSpace = false
    let failure = await #expect(throws: ScreenPinError.self) {
        try await resolver.scrollOnce(target: target, distance: 60, token: desktop.token)
    }
    #expect(failure?.code == .displayChanged)
    #expect(desktop.deliveries == [.directedEvent])
}

@MainActor @Test func scrollTargetDriverFailureDoesNotReplayOnAnotherChannel() async throws {
    let desktop = try TargetDesktop()
    desktop.control = desktop.focus
    let resolver = ScrollTargetResolver(desktop: desktop)
    let target = try await desktop.resolve(resolver)
    #expect(target.driver == .accessibility)
    desktop.successful = false
    let mode = try await resolver.attemptScroll(target: target, distance: 11, token: desktop.token)
    #expect(mode == .manual)
    let failure = await #expect(throws: ScreenPinError.self) {
        try await resolver.scrollOnce(target: target, distance: 11, token: desktop.token)
    }
    #expect(failure?.code == .targetLost)
    #expect(desktop.deliveries == [.accessibility])
}

@MainActor @Test func scrollTargetCancellationAtLastCheckPreventsDelivery() async throws {
    let desktop = try TargetDesktop()
    let resolver = ScrollTargetResolver(desktop: desktop)
    let target = try await desktop.resolve(resolver)
    desktop.cancelAtValidation = true
    let job = Task {
        try await resolver.scrollOnce(target: target, distance: 23, token: desktop.token)
    }
    let failure = await #expect(throws: ScreenPinError.self) { try await job.value }
    #expect(failure?.code == .cancelled)
    #expect(desktop.deliveries.isEmpty)
}

@MainActor @Test func scrollTargetBuildsOnlyDownwardPixelWheelWithoutPosting() throws {
    let point = CGPoint(x: -360, y: 260)
    let event = try #require(DirectedScrollDriver.event(at: point, distance: 42.8))
    #expect(event.location == point && event.flags.isEmpty)
    #expect(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == -42)
    #expect(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == 0)
    #expect(DirectedScrollDriver.event(at: point, distance: 0.8) == nil)
}

@MainActor @Test func scrollTargetOcclusionCannotSelectUnderlyingWindow() throws {
    let selection = CGRect(x: -120, y: 30, width: 80, height: 70)
    func row(_ pid: Int32, _ rect: CGRect) -> [String: Any] {
        [
            kCGWindowBounds as String: rect.dictionaryRepresentation,
            kCGWindowOwnerPID as String: pid, kCGWindowNumber as String: UInt32(7),
            kCGWindowLayer as String: 0,
        ]
    }
    let full = row(101, selection)
    let partial = row(101, selection.offsetBy(dx: -10, dy: 0))
    let foreign = row(102, selection)
    let current = ForegroundTargetValidator.firstHit(in: [full], selection: selection, pid: 101)
    #expect(current?.id.rawValue == 7)
    for obstruction in [partial, foreign] {
        let hit = ForegroundTargetValidator.firstHit(
            in: [obstruction, full],
            selection: selection,
            pid: 101
        )
        #expect(hit == nil)
    }
}

@MainActor @Test func scrollCaptureWindowTracksMovementWithoutAuthorizingInput() throws {
    let box = CGRect(x: 20, y: 40, width: 300, height: 500)
    let center = CGPoint(x: 100, y: 100)
    func row(_ pid: Int32, _ number: UInt32, _ rect: CGRect, _ layer: Int = 0) -> [String: Any] {
        [
            kCGWindowBounds as String: rect.dictionaryRepresentation,
            kCGWindowOwnerPID as String: pid, kCGWindowNumber as String: number,
            kCGWindowLayer as String: layer,
        ]
    }
    let full = row(101, 7, box)
    let cover = row(102, 8, box, 8)
    func passive(_ rows: [[String: Any]]) -> ForegroundTargetValidator.Row? {
        ForegroundTargetValidator.captureWindow(in: rows, center: center, pid: 101)
    }
    let original = try #require(passive([cover, full]))
    #expect(original.id.rawValue == 7)
    #expect(ForegroundTargetValidator.firstHit(in: [cover, full], selection: box, pid: 101) == nil)
    #expect(passive([cover]) == nil)
    #expect(passive([row(101, 7, box.offsetBy(dx: 10, dy: 0))]) != original)
    #expect(passive([row(101, 9, box), full]) != original)
    #expect(passive([row(102, 9, box), full]) == nil)
}

@MainActor @Test func scrollTargetRequiresIndependentEvidenceForInvisibleDockSurface() {
    typealias Validator = ForegroundTargetValidator
    let screen = CGRect(x: -2000, y: 0, width: 2000, height: 1200)
    let box = CGRect(x: -1500, y: 40, width: 300, height: 500)
    func row(_ owner: Int32, _ layer: Int, _ number: UInt32, _ rect: CGRect) -> [String: Any] {
        [
            kCGWindowBounds as String: rect.dictionaryRepresentation,
            kCGWindowOwnerPID as String: owner, kCGWindowNumber as String: number,
            kCGWindowLayer as String: layer,
        ]
    }
    let level = Int(CGWindowLevelForKey(.dockWindow))
    let surface = row(102, level, 8, screen)
    let target = row(101, 0, 7, box)
    func accepts(_ covers: [[String: Any]], visible: Set<UInt32> = [7], miss: CGPoint? = nil)
        -> Bool
    {
        let visibility = Validator.Visibility(
            display: screen,
            visible: visible,
            isDock: { $0 == 102 },
            hit: { $0 == miss ? 8 : 7 }
        )
        return Validator.firstHit(
            in: covers + [target],
            selection: box,
            pid: 101,
            visibility: visibility
        )?.id.rawValue == 7
    }
    #expect(accepts([surface]))
    #expect(!accepts([surface], visible: []))
    #expect(!accepts([surface], visible: [7, 8]))
    #expect(!accepts([surface], miss: CGPoint(x: box.midX, y: box.midY)))
    #expect(!accepts([surface], miss: CGPoint(x: box.minX + 15, y: box.minY + 25)))
    #expect(!accepts([row(103, level, 9, screen)]))
    #expect(!accepts([row(102, level, 8, box)]))
    #expect(!accepts([row(102, 23, 8, screen)]))
    #expect(!accepts([surface, row(103, 0, 9, box)]))
    #expect(!accepts([surface, [:]]))
}

@MainActor @Test func chromeWheelRejectsModifiersAndButtons() throws {
    let resolver = ScrollTargetResolver(desktop: try TargetDesktop())
    #expect(!resolver.chromeWheelEnabled)
    #expect(ChromeWheelDriver.accepts([], buttons: 0))
    #expect(!ChromeWheelDriver.accepts([], buttons: 1))
    #expect(!ChromeWheelDriver.accepts(.control, buttons: 0))
    #expect(!ChromeWheelDriver.accepts(.shift, buttons: 0))
    #expect(!ChromeWheelDriver.accepts(.command, buttons: 0))
    #expect(!ChromeWheelDriver.accepts(.option, buttons: 0))
}

import Foundation

public enum SettingsLoad: Sendable, Equatable {
    case ready(SettingsV1)
    case missing
    case corrupt(UUID)
    case incompatible(schemaVersion: Int)
}

public enum RecoveryCleanup: Codable, Sendable, Equatable {
    case preserve
    case requested(actionID: ActionID, settingsGeneration: UInt64)
}

public struct Hotkey: Codable, Sendable, Hashable {
    public let keyCode: UInt32
    public let modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public static let defaultCapture = Hotkey(keyCode: 122, modifiers: 0)
    public static let functionKeys: [UInt32] = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,
    ]

    // Carbon command, shift, option and control.
    var isValid: Bool {
        keyCode <= 127 && (modifiers != 0 || Self.functionKeys.contains(keyCode))
            && modifiers & ~0x1B00 == 0
    }
}

public struct CapturePreferences: Sendable, Equatable {
    public var captureHotkey: Hotkey? = .defaultCapture
    public var confirmCaptureExit = true
    public var pinHotkey: Hotkey?
    public var scrollPauseHotkey = Hotkey(keyCode: 35, modifiers: 6144)
    public init() {}
}

public struct PinPreferences: Sendable, Equatable {
    public var restorePinsOnLaunch = false
    public var recoveryCleanup = RecoveryCleanup.preserve
    public init() {}
}

public struct AnnotationPreferences: Sendable, Equatable {
    public var defaultStroke = StrokeStyle()
    public var defaultText = TextStyle()
    public var mosaicBlockSize = 12
    public init() {}
}

public struct SettingsDraft: Sendable, Equatable {
    public var capture = CapturePreferences()
    public var pin = PinPreferences()
    public var annotation = AnnotationPreferences()
    public init() {}
}

public struct SettingsV1: Sendable, Equatable, Codable {
    public let draft: SettingsDraft
    public let generation: UInt64
    public var restorePinsOnLaunch: Bool { draft.pin.restorePinsOnLaunch }
    public var recoveryCleanup: RecoveryCleanup { draft.pin.recoveryCleanup }

    public init(validating draft: SettingsDraft, generation: UInt64) throws(ScreenPinError) {
        let capture = draft.capture
        let keys = [capture.captureHotkey, capture.pinHotkey, capture.scrollPauseHotkey].compactMap
        { $0 }
        let style = draft.annotation
        guard generation > 0, Set(keys).count == keys.count, keys.allSatisfy(\.isValid),
            style.defaultStroke.color.isValid, (0.5...64).contains(style.defaultStroke.width),
            style.defaultText.color.isValid, (8...256).contains(style.defaultText.size),
            (4...64).contains(style.mosaicBlockSize)
        else { throw ScreenPinError(.invalidInput, operation: "settings") }
        if case .requested(_, let target) = draft.pin.recoveryCleanup {
            guard !draft.pin.restorePinsOnLaunch, target == generation else {
                throw ScreenPinError(.invalidInput, operation: "settingsCleanup")
            }
        }
        self.draft = draft
        self.generation = generation
    }

    private enum Field: String, CodingKey {
        case schemaVersion, generation, restorePinsOnLaunch, recoveryCleanup
        case captureHotkey, confirmCaptureExit, pinHotkey, scrollPauseHotkey, defaultStroke,
            defaultText, mosaicBlockSize
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Field.self)
        guard try fields.decode(Int.self, forKey: .schemaVersion) == 1 else {
            throw ScreenPinError(.incompatibleSchema, operation: "settings")
        }
        let generation = try fields.decode(UInt64.self, forKey: .generation)
        var draft = SettingsDraft()
        draft.pin.restorePinsOnLaunch = try fields.decode(Bool.self, forKey: .restorePinsOnLaunch)
        draft.pin.recoveryCleanup = try fields.decode(
            RecoveryCleanup.self,
            forKey: .recoveryCleanup
        )
        draft.capture.captureHotkey =
            try fields.decodeIfPresent(Hotkey.self, forKey: .captureHotkey) ?? .defaultCapture
        draft.capture.confirmCaptureExit =
            try fields.decodeIfPresent(Bool.self, forKey: .confirmCaptureExit) ?? true
        draft.capture.pinHotkey = try fields.decodeIfPresent(Hotkey.self, forKey: .pinHotkey)
        if fields.contains(.scrollPauseHotkey) {
            draft.capture.scrollPauseHotkey = try fields.decode(
                Hotkey.self,
                forKey: .scrollPauseHotkey
            )
        }
        if fields.contains(.defaultStroke) {
            draft.annotation.defaultStroke = try fields.decode(
                StrokeStyle.self,
                forKey: .defaultStroke
            )
        }
        if fields.contains(.defaultText) {
            draft.annotation.defaultText = try fields.decode(TextStyle.self, forKey: .defaultText)
        }
        if fields.contains(.mosaicBlockSize) {
            draft.annotation.mosaicBlockSize = try fields.decode(Int.self, forKey: .mosaicBlockSize)
        }
        try self.init(validating: draft, generation: generation)
    }

    public func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: Field.self)
        try fields.encode(1, forKey: .schemaVersion)
        try fields.encode(generation, forKey: .generation)
        try fields.encode(restorePinsOnLaunch, forKey: .restorePinsOnLaunch)
        try fields.encode(recoveryCleanup, forKey: .recoveryCleanup)
        try fields.encode(draft.capture.captureHotkey, forKey: .captureHotkey)
        try fields.encode(draft.capture.confirmCaptureExit, forKey: .confirmCaptureExit)
        try fields.encode(draft.capture.pinHotkey, forKey: .pinHotkey)
        try fields.encode(draft.capture.scrollPauseHotkey, forKey: .scrollPauseHotkey)
        try fields.encode(draft.annotation.defaultStroke, forKey: .defaultStroke)
        try fields.encode(draft.annotation.defaultText, forKey: .defaultText)
        try fields.encode(draft.annotation.mosaicBlockSize, forKey: .mosaicBlockSize)
    }
}

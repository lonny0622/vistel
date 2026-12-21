// swift-tools-version: 6.2
import PackageDescription

let concurrencySettings: [SwiftSetting] = [
    .defaultIsolation(nil),
    .unsafeFlags([
        "-strict-concurrency=complete", "-warnings-as-errors", "-disable-upcoming-feature",
        "NonisolatedNonsendingByDefault",
    ]),
]

let package = Package(
    name: "ScreenPinKit",
    platforms: [.macOS("14.4")],
    products: [
        .library(name: "ScreenPinCore", targets: ["ScreenPinCore"]),
        .library(name: "ScreenPinApplication", targets: ["ScreenPinApplication"]),
        .library(name: "ScreenPinImaging", targets: ["ScreenPinImaging"]),
        .library(name: "ScreenPinMacPlatform", targets: ["ScreenPinMacPlatform"]),
    ],
    targets: [
        .target(name: "ScreenPinCore", swiftSettings: concurrencySettings),
        .target(
            name: "ScreenPinApplication",
            dependencies: ["ScreenPinCore"],
            swiftSettings: concurrencySettings
        ),
        .target(
            name: "ScreenPinImaging",
            dependencies: ["ScreenPinCore", "ScreenPinApplication"],
            swiftSettings: concurrencySettings
        ),
        .target(
            name: "ScreenPinMacPlatform",
            dependencies: ["ScreenPinCore", "ScreenPinApplication", "ScreenPinImaging"],
            swiftSettings: concurrencySettings
        ),
        .testTarget(
            name: "ScreenPinCoreTests",
            dependencies: ["ScreenPinCore"],
            swiftSettings: concurrencySettings
        ),
        .testTarget(
            name: "ScreenPinApplicationTests",
            dependencies: ["ScreenPinApplication", "ScreenPinCore"],
            swiftSettings: concurrencySettings
        ),
        .testTarget(
            name: "ScreenPinImagingTests",
            dependencies: ["ScreenPinImaging", "ScreenPinApplication", "ScreenPinCore"],
            swiftSettings: concurrencySettings
        ),
        .testTarget(
            name: "ScreenPinMacPlatformTests",
            dependencies: ["ScreenPinMacPlatform", "ScreenPinCore", "ScreenPinImaging"],
            swiftSettings: concurrencySettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

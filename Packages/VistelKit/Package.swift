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
    name: "VistelKit",
    platforms: [.macOS("14.4")],
    products: [
        .library(name: "VistelCore", targets: ["VistelCore"]),
        .library(name: "VistelApplication", targets: ["VistelApplication"]),
        .library(name: "VistelImaging", targets: ["VistelImaging"]),
        .library(name: "VistelMacPlatform", targets: ["VistelMacPlatform"]),
    ],
    targets: [
        .target(name: "VistelCore", swiftSettings: concurrencySettings),
        .target(
            name: "VistelApplication",
            dependencies: ["VistelCore"],
            swiftSettings: concurrencySettings
        ),
        .target(
            name: "VistelImaging",
            dependencies: ["VistelCore", "VistelApplication"],
            swiftSettings: concurrencySettings
        ),
        .target(
            name: "VistelMacPlatform",
            dependencies: ["VistelCore", "VistelApplication", "VistelImaging"],
            swiftSettings: concurrencySettings
        ),
        .testTarget(
            name: "VistelCoreTests",
            dependencies: ["VistelCore"],
            swiftSettings: concurrencySettings
        ),
        .testTarget(
            name: "VistelApplicationTests",
            dependencies: ["VistelApplication", "VistelCore"],
            swiftSettings: concurrencySettings
        ),
        .testTarget(
            name: "VistelImagingTests",
            dependencies: ["VistelImaging", "VistelApplication", "VistelCore"],
            swiftSettings: concurrencySettings
        ),
        .testTarget(
            name: "VistelMacPlatformTests",
            dependencies: ["VistelMacPlatform", "VistelCore", "VistelImaging"],
            swiftSettings: concurrencySettings
        ),
    ],
    swiftLanguageModes: [.v6]
)

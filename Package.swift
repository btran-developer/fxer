// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "FXer",
    platforms: [.macOS(.v26)],
    targets: [
        // Everything that can be tested without a window. No UI imports here.
        .target(name: "FXCore"),
        .executableTarget(
            name: "FXer",
            dependencies: ["FXCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "FXCoreTests", dependencies: ["FXCore"]),
    ],
    swiftLanguageModes: [.v6]
)

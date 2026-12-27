// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "FXer",
    platforms: [.macOS(.v26)],
    dependencies: [
        // The only outside code in FXer: it keeps the app up to date. This is 2.11.1, named by its commit, so that a build can never pick up anything else.
        .package(url: "https://github.com/sparkle-project/Sparkle", revision: "7653e0fd5fedeac1951de8059ca891396f8b808c"),
    ],
    targets: [
        // Everything that can be tested without a window. No UI imports here.
        .target(name: "FXCore"),
        .executableTarget(
            name: "FXer",
            dependencies: ["FXCore", .product(name: "Sparkle", package: "Sparkle")],
            swiftSettings: [.defaultIsolation(MainActor.self)],
            // Where scripts/build.sh puts Sparkle.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@loader_path/../Frameworks"])]
        ),
        .testTarget(name: "FXCoreTests", dependencies: ["FXCore"]),
    ],
    swiftLanguageModes: [.v6]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HotkeyRouter",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "HotkeyRouterPreview", targets: ["RouterApp"]),
        .executable(name: "HotkeyRouterMonitor", targets: ["RouterMonitor"])
    ],
    targets: [
        // Sparkle 2.11.1, pinned to the upstream SwiftPM artifact.
        .binaryTarget(
            name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "a2117a9371eae8058cee212525e16c0613b553ab068e66e70642e3b0a3ef9628"
        ),
        .target(name: "RouterCore"),
        .target(name: "RouterDiscovery", dependencies: ["RouterCore"]),
        .executableTarget(name: "RouterMonitor", dependencies: ["RouterDiscovery", "RouterCore", "RouterStorage", "RouterDesign", "Sparkle"]),
        .testTarget(name: "RouterDiscoveryTests", dependencies: ["RouterDiscovery", "RouterCore", "RouterMonitor", "RouterStorage", "RouterDesign"]),
        .target(name: "RouterStorage", dependencies: ["RouterCore"]),
        .target(name: "RouterDesign", dependencies: ["RouterCore"]),
        .executableTarget(name: "RouterApp", dependencies: ["RouterCore", "RouterDesign"]),
        .testTarget(name: "RouterCoreTests", dependencies: ["RouterCore", "RouterStorage"])
    ]
)

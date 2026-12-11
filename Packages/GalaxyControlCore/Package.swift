// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GalaxyControlCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "GalaxyControlCore", targets: ["GalaxyControlCore"])
    ],
    targets: [
        .target(
            name: "GalaxyControlCore",
            path: "Sources/GalaxyControlCore"
        ),
        .testTarget(
            name: "GalaxyControlCoreTests",
            dependencies: ["GalaxyControlCore"],
            path: "Tests/GalaxyControlCoreTests"
        )
    ],
    swiftLanguageModes: [.v5]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DealRadarCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "DealRadarCore",
            targets: ["DealRadarCore"]
        ),
    ],
    targets: [
        .target(
            name: "DealRadarCore"
        ),
        .testTarget(
            name: "DealRadarCoreTests",
            dependencies: ["DealRadarCore"]
        ),
    ]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DotaOptimizer",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "DotaOptimizerCore",
            targets: ["DotaOptimizerCore"]
        ),
        .executable(
            name: "DotaOptimizer",
            targets: ["DotaOptimizerApp"]
        )
    ],
    targets: [
        .target(
            name: "DotaOptimizerCore",
            path: "Sources/DotaOptimizerCore"
        ),
        .executableTarget(
            name: "DotaOptimizerApp",
            dependencies: ["DotaOptimizerCore"],
            path: "Sources/DotaOptimizerApp"
        ),
        .testTarget(
            name: "DotaOptimizerCoreTests",
            dependencies: ["DotaOptimizerCore"],
            path: "Tests/DotaOptimizerCoreTests"
        )
    ]
)

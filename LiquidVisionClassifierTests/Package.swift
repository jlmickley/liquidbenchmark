// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LiquidVisionClassifierTests",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "LiquidVisionClassifierCore", targets: ["LiquidVisionClassifierCore"]),
        .executable(name: "LiquidVisionClassifierUnitTests", targets: ["LiquidVisionClassifierUnitTests"]),
    ],
    targets: [
        .target(name: "LiquidVisionClassifierCore", path: "Sources/LiquidVisionClassifierCore"),
        .executableTarget(
            name: "LiquidVisionClassifierUnitTests",
            dependencies: ["LiquidVisionClassifierCore"],
            path: "Tests/LiquidVisionClassifierUnitTests"
        )
    ]
)

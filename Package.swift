// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Codeeee",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CodeeeeCore",
            targets: ["CodeeeeCore"]
        ),
        .executable(
            name: "CodeeeeApp",
            targets: ["CodeeeeApp"]
        )
    ],
    targets: [
        .target(
            name: "CodeeeeCore",
            path: "Sources/CodeeeeCore"
        ),
        .executableTarget(
            name: "CodeeeeApp",
            dependencies: ["CodeeeeCore"],
            path: "Sources/CodeeeeApp",
            resources: [
                .copy("Resources/Monaco")
            ]
        ),
        .testTarget(
            name: "CodeeeeCoreTests",
            dependencies: ["CodeeeeCore"],
            path: "Tests/CodeeeeCoreTests"
        )
    ]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CodeViewer",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CodeViewerCore",
            targets: ["CodeViewerCore"]
        ),
        .executable(
            name: "CodeViewerApp",
            targets: ["CodeViewerApp"]
        )
    ],
    targets: [
        .target(
            name: "CodeViewerCore",
            path: "Sources/CodeViewerCore"
        ),
        .executableTarget(
            name: "CodeViewerApp",
            dependencies: ["CodeViewerCore"],
            path: "Sources/CodeViewerApp",
            resources: [
                .copy("Resources/Monaco")
            ]
        ),
        .testTarget(
            name: "CodeViewerCoreTests",
            dependencies: ["CodeViewerCore"],
            path: "Tests/CodeViewerCoreTests"
        )
    ]
)

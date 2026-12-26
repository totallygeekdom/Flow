// swift-tools-version: 5.10
import PackageDescription

// FlowCore holds everything that is not UI: models, the YouTube client,
// recommendations and sync. Keeping it in a package means it can be built
// and tested with `swift test` without opening Xcode.
let package = Package(
    name: "FlowCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FlowCore", targets: ["FlowCore"]),
    ],
    targets: [
        .target(name: "FlowCore"),
        .testTarget(name: "FlowCoreTests", dependencies: ["FlowCore"]),
    ]
)

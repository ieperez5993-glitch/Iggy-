// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "IggyCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "SwipeCore", targets: ["SwipeCore"]),
        .library(name: "DictationCore", targets: ["DictationCore"]),
    ],
    targets: [
        .target(name: "SwipeCore", resources: [.process("Resources")]),
        .target(name: "DictationCore"),
        .testTarget(name: "SwipeCoreTests", dependencies: ["SwipeCore"]),
        .testTarget(name: "DictationCoreTests", dependencies: ["DictationCore"]),
    ]
)

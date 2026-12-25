// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SelcaEngine",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "SelcaEngine", targets: ["SelcaEngine"])
    ],
    targets: [
        .target(name: "SelcaEngine"),
        .testTarget(name: "SelcaEngineTests", dependencies: ["SelcaEngine"]),
    ]
)

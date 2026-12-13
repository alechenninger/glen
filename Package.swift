// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Glen",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "DellUSB", linkerSettings: [.linkedFramework("IOKit")]),
        .executableTarget(name: "Glen", dependencies: ["DellUSB"]),
        .testTarget(name: "GlenTests", dependencies: ["Glen"]),
    ]
)

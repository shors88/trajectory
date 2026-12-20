// swift-tools-version:5.9
// Lets `swift test` check the calorie, strength and import logic without Xcode or a simulator.
// The app itself compiles the same files through Ration.xcodeproj.
import PackageDescription

let package = Package(
    name: "RationCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    targets: [
        .target(name: "RationCore", path: "Ration/Core"),
        .testTarget(name: "RationCoreTests", dependencies: ["RationCore"], path: "Tests/RationCoreTests"),
    ]
)

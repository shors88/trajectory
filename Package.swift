// swift-tools-version:5.9
// Lets `swift test` check the calorie, strength and import logic without Xcode or a simulator.
// The app itself compiles the same files through Trajectory.xcodeproj.
import PackageDescription

let package = Package(
    name: "TrajectoryCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    targets: [
        .target(name: "TrajectoryCore", path: ".", exclude: ["Config", "Widget", "docs", "README.md", "Trajectory.xcodeproj", "Trajectory/Assets.xcassets", "Trajectory/Services", "Trajectory/Views", "Trajectory/TrajectoryApp.swift", "Trajectory/Trajectory.entitlements", "weights.csv", "load-phone.sh"], sources: ["Trajectory/Core", "Shared"]),
        .testTarget(name: "TrajectoryCoreTests", dependencies: ["TrajectoryCore"], path: "Tests/TrajectoryCoreTests"),
    ]
)

// swift-tools-version:5.9
// Lets `swift test` check the calorie, strength and import logic without Xcode or a simulator.
// The app itself compiles the same files through Trajectory.xcodeproj.
import PackageDescription

let package = Package(
    name: "TrajectoryCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    targets: [
        .target(name: "TrajectoryCore", path: "Trajectory/Core"),
        .testTarget(name: "TrajectoryCoreTests", dependencies: ["TrajectoryCore"], path: "Tests/TrajectoryCoreTests"),
    ]
)

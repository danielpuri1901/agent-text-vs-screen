// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "agent-text-vs-screen",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "AXDiffCore"),
        .executableTarget(name: "axdiff", dependencies: ["AXDiffCore"]),
        .executableTarget(name: "testapp", dependencies: ["AXDiffCore"], path: "Sources/TestApp"),
        .executableTarget(name: "check", dependencies: ["AXDiffCore"], path: "Sources/Check"),
    ],
    swiftLanguageModes: [.v5]
)

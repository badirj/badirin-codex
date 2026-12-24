// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "CodexPanel", platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "CodexPanel"),
        .testTarget(name: "CodexPanelTests", dependencies: ["CodexPanel"])
    ]
)

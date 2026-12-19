// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Drag",
    platforms: [.macOS(.v13)],
    targets: [.executableTarget(name: "Drag", path: "Sources/Drag")]
)

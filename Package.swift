// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HardwareHub",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "HardwareHub", path: "Sources/HardwareHub")
    ]
)

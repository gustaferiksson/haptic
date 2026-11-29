// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "HapticCore",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "HapticCore", targets: ["HapticCore"])
    ],
    targets: [
        .target(name: "HapticCore")
    ]
)

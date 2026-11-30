// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "QuickChat",
    platforms: [.macOS(.v13)],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(
            name: "QuickChat",
            dependencies: [.product(name: "SwiftLLMKit", package: "SwiftLLMKit")]
        ),
    ]
)

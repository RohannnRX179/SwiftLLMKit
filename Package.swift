// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SwiftLLMKit",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        .library(name: "SwiftLLMKit", targets: ["SwiftLLMKit"]),
    ],
    targets: [
        .target(
            name: "SwiftLLMKit",
            path: "Sources/SwiftLLMKit"
        ),
        .testTarget(
            name: "SwiftLLMKitTests",
            dependencies: ["SwiftLLMKit"],
            path: "Tests/SwiftLLMKitTests",
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)

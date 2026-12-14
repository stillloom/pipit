// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Pipit",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Pipit", targets: ["Pipit"])],
    targets: [
        .target(name: "PipitCore", resources: [.copy("Gallery"), .copy("Renderer.js")]),
        .executableTarget(name: "Pipit", dependencies: ["PipitCore"]),
        .testTarget(name: "PipitCoreTests", dependencies: ["PipitCore"])
    ]
)

// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacDiskGuard",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "MacDiskGuard", targets: ["MacDiskGuard"])
    ],
    targets: [
        .executableTarget(
            name: "MacDiskGuard",
            path: "Sources/MacDiskGuard"
        )
    ]
)

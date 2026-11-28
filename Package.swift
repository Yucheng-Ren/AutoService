// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "AutoService",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "AutoService", targets: ["AutoService"])
    ],
    targets: [
        .executableTarget(
            name: "AutoService"
        ),
        .testTarget(
            name: "AutoServiceTests",
            dependencies: ["AutoService"]
        )
    ]
)

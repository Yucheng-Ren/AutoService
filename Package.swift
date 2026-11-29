// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "AutoStart",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "AutoStart", targets: ["AutoStart"])
    ],
    targets: [
        .executableTarget(
            name: "AutoStart"
        ),
        .testTarget(
            name: "AutoStartTests",
            dependencies: ["AutoStart"]
        )
    ]
)

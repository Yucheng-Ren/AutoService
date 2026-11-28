// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "ToolServ",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "ToolServ", targets: ["ToolServ"])
    ],
    targets: [
        .executableTarget(
            name: "ToolServ"
        ),
        .testTarget(
            name: "ToolServTests",
            dependencies: ["ToolServ"]
        )
    ]
)

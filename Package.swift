// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Dayframe",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(name: "Dayframe", targets: ["Dayframe"]),
    ],
    targets: [
        .target(name: "DayframeCore"),
        .executableTarget(
            name: "Dayframe",
            dependencies: ["DayframeCore"]
        ),
        .testTarget(
            name: "DayframeTests",
            dependencies: ["DayframeCore"]
        ),
    ]
)

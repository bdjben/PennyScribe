// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PennyScribe",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "MeetingScribeCore", targets: ["MeetingScribeCore"]),
        .executable(name: "PennyScribe", targets: ["PennyScribe"])
    ],
    targets: [
        .target(
            name: "MeetingScribeCore",
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .executableTarget(
            name: "PennyScribe",
            dependencies: ["MeetingScribeCore"],
            path: "Sources/MeetingScribe",
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .testTarget(
            name: "MeetingScribeCoreTests",
            dependencies: ["MeetingScribeCore"]
        )
    ]
)

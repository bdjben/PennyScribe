// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MeetingScribe",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "MeetingScribeCore", targets: ["MeetingScribeCore"]),
        .executable(name: "MeetingScribe", targets: ["MeetingScribe"])
    ],
    targets: [
        .target(
            name: "MeetingScribeCore",
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .executableTarget(
            name: "MeetingScribe",
            dependencies: ["MeetingScribeCore"],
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

// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Telemetry",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.9.5"),
    ],
    targets: [
        .target(name: "CSystem", path: "Sources/CSystem"),
        .executableTarget(
            name: "Telemetry",
            dependencies: ["CSystem", .product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Telemetry",
            swiftSettings: [.defaultIsolation(MainActor.self)],
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .testTarget(
            name: "TelemetryTests",
            dependencies: ["Telemetry"],
            path: "Tests/TelemetryTests",
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ]
)

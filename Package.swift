// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Telemetry",
    platforms: [.macOS(.v15)],
    targets: [
        // C declarations for the SMC struct layout and the private IOHID sensor API.
        .target(name: "CSystem", path: "Sources/CSystem"),
        .executableTarget(
            name: "Telemetry",
            dependencies: ["CSystem"],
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

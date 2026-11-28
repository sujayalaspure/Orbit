// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Orbit",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Orbit",
            path: "Sources/Orbit",
            swiftSettings: [.unsafeFlags(["-Osize"], .when(configuration: .release))],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("QuartzCore"),
            ]
        ),
        .testTarget(
            name: "OrbitTests",
            dependencies: ["Orbit"],
            path: "Tests/OrbitTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)

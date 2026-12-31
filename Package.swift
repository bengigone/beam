// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Beam",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "BeamCore", targets: ["BeamCore"]),
        .executable(name: "Beam", targets: ["Beam"]),
    ],
    targets: [
        .target(
            name: "BeamCore",
            path: "Sources/BeamCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Security"),
            ]
        ),
        .executableTarget(
            name: "Beam",
            dependencies: ["BeamCore"],
            path: "Sources/Beam",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .testTarget(
            name: "BeamCoreTests",
            dependencies: ["BeamCore"],
            path: "Tests/BeamCoreTests"
        ),
    ]
)

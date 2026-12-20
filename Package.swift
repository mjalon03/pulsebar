// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PulseBar",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "PulseBar", targets: ["PulseBar"]),
        .library(name: "PulseBarCore", targets: ["PulseBarCore"]),
    ],
    targets: [
        .target(
            name: "PulseBarCore",
            linkerSettings: [
                .linkedFramework("Security"),
            ]
        ),
        .executableTarget(
            name: "PulseBar",
            dependencies: ["PulseBarCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(
            name: "PulseBarCoreTests",
            dependencies: ["PulseBarCore"]
        ),
    ]
)

// swift-tools-version: 6.2
import PackageDescription

// SonyKit: Sony's headphone control protocol (both generations), the macOS Bluetooth RFCOMM link, and a
// simulated headset for tests and the app's demo mode. No UI in here.
let package = Package(
    name: "SonyKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SonyKit", targets: ["SonyKit"]),
    ],
    targets: [
        .target(
            name: "SonyKit",
            linkerSettings: [.linkedFramework("IOBluetooth")]
        ),
        .testTarget(
            name: "SonyKitTests",
            dependencies: ["SonyKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)

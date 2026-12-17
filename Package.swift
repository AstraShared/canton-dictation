// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CantonDictation",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "CantonDictation", targets: ["CantonDictation"])
    ],
    targets: [
        .executableTarget(
            name: "CantonDictation",
            path: "Sources/CantonDictation",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)

// swift-tools-version: 6.0
import Foundation
import PackageDescription

let packageDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let libsDir = packageDir + "/Libs"

let package = Package(
    name: "EpubListenerApp",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .executable(name: "EpubListenerApp", targets: ["EpubListenerApp"])
    ],
    dependencies: [
        .package(path: "../Vendor/FluidAudio")
    ],
    targets: [
        .target(
            name: "CEpubCoreFFI",
            path: "Sources/CEpubCoreFFI",
            publicHeadersPath: "include"
        ),
        .target(
            name: "EpubCoreBindings",
            dependencies: ["CEpubCoreFFI"],
            path: "Sources/EpubCoreBindings",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .unsafeFlags(["-L", libsDir, "-lepub_core"]),
                .linkedFramework("Security"),
                .linkedFramework("SystemConfiguration")
            ]
        ),
        .executableTarget(
            name: "EpubListenerApp",
            dependencies: [
                "EpubCoreBindings",
                .product(name: "FluidAudio", package: "FluidAudio")
            ],
            path: "Sources/EpubListenerApp",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .unsafeFlags(["-L", libsDir, "-lepub_core"]),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreML"),
                .linkedFramework("MediaPlayer")
            ]
        )
    ]
)

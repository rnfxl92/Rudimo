// swift-tools-version:6.0
import PackageDescription

// The audio engine runs on the real-time render thread, which must not allocate. Unoptimized Swift
// allocates for ordinary value mutations, so this package is always compiled with optimization —
// also in Debug builds of the app.
let package = Package(
    name: "RudimoAudio",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "RudimoAudio", type: .dynamic, targets: ["RudimoAudio"]),
    ],
    targets: [
        .target(
            name: "RudimoAudio",
            resources: [.copy("Resources/StageSnare")],
            swiftSettings: [.unsafeFlags(["-O"])]
        ),
    ]
)

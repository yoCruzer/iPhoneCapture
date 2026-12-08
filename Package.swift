// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "LongScreenshot",
    platforms: [.iOS("18.0"), .macOS(.v14)],
    products: [
        .library(name: "StitchCore", targets: ["StitchCore"]),
        .library(name: "CaptureMedia", targets: ["CaptureMedia"]),
    ],
    targets: [
        .target(name: "StitchCore"),
        .target(name: "CaptureMedia", dependencies: ["StitchCore"]),
        .testTarget(name: "StitchCoreTests", dependencies: ["StitchCore"]),
        .testTarget(name: "CaptureMediaTests", dependencies: ["CaptureMedia", "StitchCore"]),
    ]
)

// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CarryMEok",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "CarryMEok", targets: ["CarryMEok"]),
        .executable(name: "carryme", targets: ["carryme"]),
        .library(name: "CarryCore", targets: ["CarryCore"]),
    ],
    dependencies: [
        // On-device Whisper speech recognition (MIT). Models download on first use.
        .package(url: "https://github.com/argmaxinc/WhisperKit.git", from: "1.1.1"),
    ],
    targets: [
        .target(name: "CarryCore", dependencies: [.product(name: "WhisperKit", package: "WhisperKit")]),
        .executableTarget(name: "CarryMEok", dependencies: ["CarryCore"]),
        .executableTarget(name: "carryme", dependencies: ["CarryCore"]),
        .testTarget(name: "CarryCoreTests", dependencies: ["CarryCore"]),
    ]
)

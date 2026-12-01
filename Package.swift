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
    targets: [
        .target(name: "CarryCore"),
        .executableTarget(name: "CarryMEok", dependencies: ["CarryCore"]),
        .executableTarget(name: "carryme", dependencies: ["CarryCore"]),
        .testTarget(name: "CarryCoreTests", dependencies: ["CarryCore"]),
    ]
)

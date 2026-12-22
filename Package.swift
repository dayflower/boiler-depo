// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BoilerDepo",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "BoilerDepoCore"),
        .executableTarget(name: "BoilerDepo", dependencies: ["BoilerDepoCore"]),
        .testTarget(name: "BoilerDepoCoreTests", dependencies: ["BoilerDepoCore"]),
    ]
)

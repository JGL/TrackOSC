// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CostumeCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "CostumeCore", targets: ["CostumeCore"]),
        .executable(name: "costume-examples", targets: ["costume-examples"]),
    ],
    targets: [
        .target(name: "CostumeCore"),
        .executableTarget(name: "costume-examples", dependencies: ["CostumeCore"]),
        .testTarget(name: "CostumeCoreTests", dependencies: ["CostumeCore"]),
    ]
)

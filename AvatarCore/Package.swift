// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AvatarCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "AvatarCore", targets: ["AvatarCore"]),
        .executable(name: "avatar-example", targets: ["avatar-example"]),
    ],
    targets: [
        // Reads glTF, GLB and VRM files into a plain description of an avatar. Foundation and simd only.
        .target(name: "AvatarCore"),
        .executableTarget(name: "avatar-example", dependencies: ["AvatarCore"]),
        .testTarget(name: "AvatarCoreTests", dependencies: ["AvatarCore"]),
    ]
)

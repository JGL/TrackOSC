// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VTubeCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "VTubeCore", targets: ["VTubeCore"]),
        .executable(name: "vts-mock", targets: ["vts-mock"]),
    ],
    targets: [
        .target(name: "VTubeCore"),
        // A stand-in for VTube Studio's plugin API, for the tests and for trying the Router without VTube Studio.
        .target(name: "VTubeMock", dependencies: ["VTubeCore"]),
        .executableTarget(name: "vts-mock", dependencies: ["VTubeMock"]),
        .testTarget(name: "VTubeCoreTests", dependencies: ["VTubeCore", "VTubeMock"]),
    ]
)

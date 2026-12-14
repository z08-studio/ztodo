// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Ztodo",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Ztodo", targets: ["Ztodo"])],
    targets: [
        .target(name: "ZtodoCore"),
        .executableTarget(name: "Ztodo", dependencies: ["ZtodoCore"]),
        .testTarget(name: "ZtodoCoreTests", dependencies: ["ZtodoCore"]),
        .testTarget(name: "ZtodoAppTests", dependencies: ["Ztodo", "ZtodoCore"])
    ]
)

// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "zTodo",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "zTodo", targets: ["Ztodo"])],
    targets: [
        .target(name: "ZtodoCore"),
        .executableTarget(name: "Ztodo", dependencies: ["ZtodoCore"],
                          resources: [.copy("Resources/TaskCompletion.wav")]),
        .testTarget(name: "ZtodoCoreTests", dependencies: ["ZtodoCore"]),
        .testTarget(name: "ZtodoAppTests", dependencies: ["Ztodo", "ZtodoCore"])
    ]
)

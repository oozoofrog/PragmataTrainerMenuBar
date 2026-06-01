// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PragmataTrainerMenuBar",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "PragmataTrainerCore",
            targets: ["PragmataTrainerCore"]
        ),
        .executable(
            name: "PragmataTrainerMenuBar",
            targets: ["PragmataTrainerMenuBar"]
        )
    ],
    targets: [
        .target(name: "PragmataTrainerCore"),
        .executableTarget(
            name: "PragmataTrainerMenuBar",
            dependencies: ["PragmataTrainerCore"]
        ),
        .testTarget(
            name: "PragmataTrainerCoreTests",
            dependencies: ["PragmataTrainerCore"]
        )
    ]
)

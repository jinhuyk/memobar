// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MemoBar",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "MemoBarCore",
            targets: ["MemoBarCore"]
        ),
        .executable(
            name: "MemoBar",
            targets: ["MemoBar"]
        )
    ],
    targets: [
        .target(
            name: "MemoBarCore"
        ),
        .executableTarget(
            name: "MemoBar",
            dependencies: ["MemoBarCore"]
        ),
        .testTarget(
            name: "MemoBarCoreTests",
            dependencies: ["MemoBarCore"]
        )
    ]
)

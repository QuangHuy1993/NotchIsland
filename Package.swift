// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotchIsland",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "NotchIsland", targets: ["NotchIsland"])
    ],
    dependencies: [
        .package(url: "https://github.com/airbnb/lottie-spm.git", from: "4.6.1")
    ],
    targets: [
        .executableTarget(
            name: "NotchIsland",
            dependencies: [
                .product(name: "Lottie", package: "lottie-spm")
            ],
            path: "Sources",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "NotchIslandTests",
            dependencies: ["NotchIsland"],
            path: "Tests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)

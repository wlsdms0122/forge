// swift-tools-version: 6.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "ForgeConformance",
    platforms: [
        .macOS(.v13)
    ],
    dependencies: [
        .package(path: "../forge"),
        .package(path: "../forge-service"),
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.1.0")
    ],
    targets: [
        .testTarget(
            name: "ForgeConformanceTests",
            dependencies: [
                .product(name: "forge", package: "forge"),
                .product(name: "forge-inbox", package: "forge-service"),
                .product(name: "forge-mailbox", package: "forge-service"),
                .product(name: "forge-job", package: "forge-service"),
                .product(name: "Yams", package: "Yams")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)

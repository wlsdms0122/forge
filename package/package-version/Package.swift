// swift-tools-version: 6.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "PackageVersion",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .plugin(name: "PackageVersion", targets: ["PackageVersion"])
    ],
    dependencies: [
        .package(url: "https://github.com/LebJe/TOMLKit.git", from: "0.6.0")
    ],
    targets: [
        .executableTarget(
            name: "PackageVersionTool",
            dependencies: [
                .product(name: "TOMLKit", package: "TOMLKit")
            ]
        ),
        .plugin(
            name: "PackageVersion",
            capability: .buildTool(),
            dependencies: ["PackageVersionTool"]
        )
    ],
    swiftLanguageModes: [.v6]
)

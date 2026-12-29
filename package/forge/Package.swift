// swift-tools-version: 6.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "Forge",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "Forge", targets: ["Forge"]),
        .executable(name: "forge", targets: ["ForgeCLI"]),
        .executable(name: "forge-inbox", targets: ["InboxCLI"]),
        .executable(name: "forge-mailbox", targets: ["MailboxCLI"]),
        .executable(name: "forge-job", targets: ["JobCLI"])
    ],
    dependencies: [
        .package(url: "https://github.com/wlsdms0122/warp-runtime-swift.git", exact: "0.1.0"),
        .package(url: "https://github.com/wlsdms0122/warp-frontend-yaml.git", exact: "0.3.0"),
        .package(url: "https://github.com/LebJe/TOMLKit.git", from: "0.6.0"),
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.1.0"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.3.0")
    ],
    targets: [
        .target(
            name: "Forge",
            dependencies: [
                .product(name: "Warp", package: "warp-runtime-swift"),
                .product(name: "WarpSyntax", package: "warp-runtime-swift"),
                .product(name: "WarpStandard", package: "warp-runtime-swift"),
                .product(name: "WarpYAML", package: "warp-frontend-yaml"),
                .product(name: "TOMLKit", package: "TOMLKit"),
                .product(name: "Yams", package: "Yams")
            ],
            plugins: ["PackageVersion"]
        ),
        .executableTarget(
            name: "ForgeCLI",
            dependencies: [
                "Forge",
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ]
        ),
        .target(name: "TerminalText"),
        .target(name: "ForgeService"),
        .target(name: "Handover"),
        .target(
            name: "Inbox",
            dependencies: ["Handover"]
        ),
        .executableTarget(
            name: "InboxCLI",
            dependencies: [
                "ForgeService",
                "Inbox",
                "TerminalText",
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ],
            plugins: ["PackageVersion"]
        ),
        .target(
            name: "Mailbox",
            dependencies: ["Handover"]
        ),
        .executableTarget(
            name: "MailboxCLI",
            dependencies: [
                "ForgeService",
                "Mailbox",
                "TerminalText",
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ],
            plugins: ["PackageVersion"]
        ),
        .target(name: "Job"),
        .executableTarget(
            name: "JobCLI",
            dependencies: [
                "ForgeService",
                "Job",
                "TerminalText",
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ],
            plugins: ["PackageVersion"]
        ),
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
        ),
        .testTarget(
            name: "ForgeTests",
            dependencies: ["Forge"]
        ),
        .testTarget(
            name: "ForgeCLITests",
            dependencies: [
                "Forge",
                "ForgeCLI"
            ]
        ),
        .testTarget(
            name: "ForgeConformanceTests",
            dependencies: [
                "ForgeCLI",
                "InboxCLI",
                "MailboxCLI",
                "JobCLI",
                .product(name: "Yams", package: "Yams")
            ]
        ),
        .testTarget(
            name: "TerminalTextTests",
            dependencies: ["TerminalText"]
        ),
        .target(
            name: "TestSupport",
            path: "Tests/TestSupport"
        ),
        .testTarget(
            name: "ForgeServiceTests",
            dependencies: [
                "ForgeService",
                "TestSupport"
            ]
        ),
        .testTarget(
            name: "HandoverTests",
            dependencies: ["Handover"]
        ),
        .testTarget(
            name: "InboxTests",
            dependencies: ["Inbox"]
        ),
        .testTarget(
            name: "InboxCLITests",
            dependencies: [
                "ForgeService",
                "Inbox",
                "InboxCLI",
                "TestSupport"
            ]
        ),
        .testTarget(
            name: "MailboxTests",
            dependencies: ["Mailbox"]
        ),
        .testTarget(
            name: "MailboxCLITests",
            dependencies: [
                "ForgeService",
                "Mailbox",
                "MailboxCLI",
                "TestSupport"
            ]
        ),
        .testTarget(
            name: "JobTests",
            dependencies: ["Job"]
        ),
        .testTarget(
            name: "JobCLITests",
            dependencies: [
                "ForgeService",
                "Job",
                "JobCLI",
                "TestSupport"
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)

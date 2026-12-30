// swift-tools-version: 6.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "ForgeService",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "forge-inbox", targets: ["InboxCLI"]),
        .executable(name: "forge-mailbox", targets: ["MailboxCLI"]),
        .executable(name: "forge-job", targets: ["JobCLI"])
    ],
    dependencies: [
        .package(path: "../package-version"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.3.0")
    ],
    targets: [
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
            plugins: [.plugin(name: "PackageVersion", package: "package-version")]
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
            plugins: [.plugin(name: "PackageVersion", package: "package-version")]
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
            plugins: [.plugin(name: "PackageVersion", package: "package-version")]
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

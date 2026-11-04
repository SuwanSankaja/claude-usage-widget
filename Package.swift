// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "ClaudeUsageWidget",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "ClaudeUsageWidget",
            path: "Sources/ClaudeUsageWidget"
        )
    ]
)

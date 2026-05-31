// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SlackGif",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "SlackGif",
            path: "Sources/SlackGif"
        )
    ]
)

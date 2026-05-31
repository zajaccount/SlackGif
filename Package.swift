// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Captura",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Captura",
            path: "Sources/Captura"
        )
    ]
)

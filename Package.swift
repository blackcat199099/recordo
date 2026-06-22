// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Recordo",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Recordo",
            path: "Sources/Recordo"
        )
    ],
    swiftLanguageModes: [.v5]
)

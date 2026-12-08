// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "LemonFile",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "LemonFile", path: "Sources/LemonFile")
    ],
    // Swift 5 language mode: avoids strict-concurrency noise around AppKit types.
    swiftLanguageModes: [.v5]
)

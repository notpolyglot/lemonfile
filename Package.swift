// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "LemonFile",
    platforms: [.macOS(.v26)],
    targets: [
        // The system libarchive (what bsdtar uses), called directly so a
        // multi-part RAR can be read as one archive.
        .target(name: "CArchive", path: "Sources/CArchive", linkerSettings: [.linkedLibrary("archive")]),
        .executableTarget(name: "LemonFile", dependencies: ["CArchive"], path: "Sources/LemonFile")
    ],
    // Swift 5 language mode: avoids strict-concurrency noise around AppKit types.
    swiftLanguageModes: [.v5]
)

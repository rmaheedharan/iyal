// swift-tools-version: 6.0
// SPK-ED (M0-11b, TD-003): TextKit 2 editor spike. No dependencies (EDITOR-SPIKE-001).
import PackageDescription

let package = Package(
    name: "SPKEditor",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "SPKEditor", path: "Sources/SPKEditor"),
        .testTarget(name: "SPKEditorTests", dependencies: ["SPKEditor"], path: "Tests/SPKEditorTests"),
    ],
    swiftLanguageModes: [.v5]
)

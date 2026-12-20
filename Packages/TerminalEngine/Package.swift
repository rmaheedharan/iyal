// swift-tools-version: 6.0
// CORE-T2 terminal package (FR-TERM-001..007; UXC-TERM-01). Owner: Aravind. Decisions: TERM-CORE-001 (libghostty-vt
// 1.1.0 is the screen core), TERM-BIN-001 (signed prebuilt XCFramework, minisign + our SHA-256 pin), TERM-XC-001
// (owner approval of this package in the Xcode project).
//
// The checksum below IS the SHA-256 pin of ghostty-vt-1.1.0.xcframework.zip (taken in run 50577771923 after the
// minisign checks passed). SwiftPM refuses the download if the bytes differ, on every machine, and nothing can
// override it. CI also checks the Ghostty minisign signature of the same file first
// (scripts/verify-libghostty-vt reads this exact checksum from this file).
import PackageDescription

let package = Package(
    name: "TerminalEngine",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "TerminalEngine", targets: ["TerminalEngine"]),
    ],
    targets: [
        .binaryTarget(
            name: "GhosttyVt",
            url: "https://release.files.ghostty.org/libghostty-vt/1.1.0/ghostty-vt-1.1.0.xcframework.zip",
            checksum: "b5f38b438b152a9814ecb17b97b8303e61a56533613034f4486af4395def236a"
        ),
        .target(name: "CIYALPTY", path: "Sources/CIYALPTY"),
        .target(
            name: "TerminalEngine",
            dependencies: ["GhosttyVt", "CIYALPTY"],
            path: "Sources/TerminalEngine",
            // libghostty-vt is a static Zig library that needs the C++ runtime (SPK-TERM-02: -lc++).
            linkerSettings: [.linkedLibrary("c++")]
        ),
        .testTarget(name: "TerminalEngineTests", dependencies: ["TerminalEngine"], path: "Tests/TerminalEngineTests"),
    ]
)

// swift-tools-version: 6.0
// SPK-MD-05 parser packaging spike. DISPOSABLE. Never merged into product modules.
// Vendors upstream github/cmark-gfm 0.29.0.gfm.14 (see VENDOR.md). No external dependencies,
// no plugins, no unsafeFlags, no binary targets.
import PackageDescription

let package = Package(
    name: "SPK-MD-cmark",
    platforms: [.macOS(.v15)],  // spike only; the product minimum OS is TD-019 and not decided here
    products: [
        .library(name: "CmarkGFMWrapper", targets: ["CmarkGFMWrapper"]),
        .executable(name: "cmark-harness", targets: ["cmark-harness"]),
    ],
    dependencies: [
        // The tiling layer (SPKMD, spike package one level up). The mapper itself does not import it;
        // only the harness and the tests build `SourceTile`s from it.
        .package(path: ".."),
    ],
    targets: [
        .target(
            name: "CCmarkGFM",
            exclude: [
                "upstream/src/case_fold_switch.inc",
                "upstream/src/entities.inc",
            ],
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("upstream/src"),
                .headerSearchPath("upstream/extensions"),
                .headerSearchPath("gen"),
            ]
        ),
        .target(name: "CmarkGFMWrapper", dependencies: ["CCmarkGFM"]),
        .executableTarget(name: "cmark-harness", dependencies: ["CmarkGFMWrapper", .product(name: "SPKMD", package: "SPK-MD")]),
        .testTarget(name: "CmarkGFMWrapperTests", dependencies: ["CmarkGFMWrapper", .product(name: "SPKMD", package: "SPK-MD")]),
    ]
)

// swift-tools-version: 6.0
// DocumentEngine (M1-17): the Markdown parser of the product. Vendors upstream github/cmark-gfm 0.29.0.gfm.14
// read-only (VENDOR.md, decision DR-K8-PARSER-003) behind the IYAL C shim and the Swift position mapper.
// No external dependencies, no plugins, no unsafeFlags, no binary targets, no linker settings.
// The header search paths point only inside this package: the vendored upstream sources include each other
// by file name, and gen/ holds the headers that CMake would generate.
import PackageDescription

let package = Package(
    name: "DocumentEngine",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "MarkdownParser", targets: ["MarkdownParser"]),
        .library(name: "AIEdits", targets: ["AIEdits"]),
        .library(name: "AIPolicy", targets: ["AIPolicy"]),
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
        .target(name: "MarkdownParser", dependencies: ["CCmarkGFM"]),
        .target(name: "AIEdits", dependencies: ["MarkdownParser"]),
        .target(name: "AIPolicy"),
        .testTarget(name: "MarkdownParserTests", dependencies: ["MarkdownParser"]),
        .testTarget(name: "AIEditsTests", dependencies: ["AIEdits", "MarkdownParser"]),
        .testTarget(name: "AIPolicyTests", dependencies: ["AIPolicy"]),
    ]
)

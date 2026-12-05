// swift-tools-version: 6.0
// SPK-MD spike (TD-004 / ADR-007). DISPOSABLE. Never merged into product modules.
import PackageDescription

let package = Package(
    name: "SPK-MD",
    products: [
        .library(name: "SPKMD", targets: ["SPKMD"]),
        .executable(name: "spkmd-bench", targets: ["spkmd-bench"]),
    ],
    targets: [
        .target(name: "SPKMD"),
        .executableTarget(name: "spkmd-bench", dependencies: ["SPKMD"]),
        .testTarget(name: "SPKMDTests", dependencies: ["SPKMD"]),
    ]
)

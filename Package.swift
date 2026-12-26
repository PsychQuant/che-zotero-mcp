// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CheZoteroMCP",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "CheZoteroMCPCore",
            targets: ["CheZoteroMCPCore"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/PsychQuant/che-mcp-kit-swift.git", .upToNextMinor(from: "0.3.0")),
        // Pinned: 2.30.6 is the release that requires mlx-swift 0.30.6. Change the two together.
        .package(url: "https://github.com/ml-explore/mlx-swift-lm.git", exact: "2.30.6"),
        .package(url: "https://github.com/ml-explore/mlx-swift.git", .upToNextMinor(from: "0.30.6")),
        .package(url: "https://github.com/kiki830621/biblatex-apa-swift.git", from: "1.0.0"),
    ],
    targets: [
        // Core library containing ZoteroReader, EmbeddingManager, and server logic
        .target(
            name: "CheZoteroMCPCore",
            dependencies: [
                .product(name: "CheMCPKit", package: "che-mcp-kit-swift"),
                .product(name: "MLXEmbedders", package: "mlx-swift-lm"),
                .product(name: "MLX", package: "mlx-swift"),
                .product(name: "BiblatexAPA", package: "biblatex-apa-swift"),
            ],
            path: "Sources/CheZoteroMCPCore"
        ),
        // Executable entry point
        .executableTarget(
            name: "CheZoteroMCP",
            dependencies: ["CheZoteroMCPCore"],
            path: "Sources/CheZoteroMCP"
        ),
        // Unit tests
        .testTarget(
            name: "CheZoteroMCPTests",
            dependencies: ["CheZoteroMCPCore"],
            path: "Tests/CheZoteroMCPTests"
        )
    ]
)

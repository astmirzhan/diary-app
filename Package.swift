// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "diary-app",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "DiaryCore", targets: ["DiaryCore"]),
        .executable(name: "DiaryApp", targets: ["DiaryApp"])
    ],
    dependencies: [
        // Pinned: newer mlx-swift (>= 0.31.5) needs swift-tools 6.3.
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", exact: "3.31.4"),
        .package(url: "https://github.com/ml-explore/mlx-swift", exact: "0.31.4"),
        .package(url: "https://github.com/huggingface/swift-huggingface", from: "0.9.0"),
        .package(url: "https://github.com/huggingface/swift-transformers", from: "1.3.0")
    ],
    targets: [
        .target(name: "DiaryCore"),
        // On-device model; kept out of DiaryCore so the core stays light and fast to test.
        .target(
            name: "DiaryAI",
            dependencies: [
                "DiaryCore",
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "MLXHuggingFace", package: "mlx-swift-lm"),
                .product(name: "HuggingFace", package: "swift-huggingface"),
                .product(name: "Tokenizers", package: "swift-transformers")
            ],
            resources: [.copy("Resources/prompt_personal.md"), .copy("Resources/prompt_knowledge.md")]
        ),
        .executableTarget(
            name: "DiaryApp",
            dependencies: ["DiaryCore", "DiaryAI"]
        ),
        .testTarget(
            name: "DiaryCoreTests",
            dependencies: ["DiaryCore"]
        )
    ]
)

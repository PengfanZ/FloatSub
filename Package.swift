// swift-tools-version: 5.10
import PackageDescription
import Foundation

#if os(Linux)
let package = Package(name: "FloatSub", targets: [
    .target(name: "CaptionCore"),
    .testTarget(name: "CaptionCoreTests", dependencies: ["CaptionCore"])
])
#else
let mlx = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Vendor/MLX/mlx").path
let package = Package(
    name: "FloatSub",
    platforms: [.macOS("14.4")],
    targets: [
        .binaryTarget(name: "llama", path: "Vendor/llama.xcframework"),
        .target(name: "CaptionCore"),
        .target(name: "QwenASR", cxxSettings: [.unsafeFlags(["-I", mlx + "/include"])],
                linkerSettings: [.unsafeFlags(["-L", mlx + "/lib"]), .linkedLibrary("mlx")]),
        .executableTarget(name: "FloatSub", dependencies: [
            "CaptionCore", "llama", "QwenASR"
        ], linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .testTarget(name: "CaptionCoreTests", dependencies: ["CaptionCore"])
    ],
    cxxLanguageStandard: .cxx20
)
#endif

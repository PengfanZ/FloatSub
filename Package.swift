// swift-tools-version: 5.10
import PackageDescription

#if os(Linux)
let package = Package(name: "FloatSub", targets: [
    .target(name: "CaptionCore"),
    .testTarget(name: "CaptionCoreTests", dependencies: ["CaptionCore"])
])
#else
let package = Package(
    name: "FloatSub",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/argmaxinc/WhisperKit.git", exact: "0.14.0")
    ],
    targets: [
        .binaryTarget(name: "llama", path: "Vendor/llama.xcframework"),
        .target(name: "CaptionCore"),
        .executableTarget(name: "FloatSub", dependencies: [
            "CaptionCore", "llama", .product(name: "WhisperKit", package: "WhisperKit")
        ], linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .testTarget(name: "CaptionCoreTests", dependencies: ["CaptionCore"])
    ]
)
#endif

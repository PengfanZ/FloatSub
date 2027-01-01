// swift-tools-version: 5.10
import PackageDescription
import Foundation

#if os(Linux)
let package = Package(name: "FloatSub", targets: [
    .target(name: "CaptionCore"),
    .testTarget(name: "CaptionCoreTests", dependencies: ["CaptionCore"])
])
#else
let tiny = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Vendor/TinyASR/libtinyasr.a").path
let package = Package(
    name: "FloatSub",
    platforms: [.macOS("14.4")],
    targets: [
        .systemLibrary(name: "TinyASR"),
        .binaryTarget(name: "llama", path: "Vendor/llama.xcframework"),
        .target(name: "CaptionCore"),
        .executableTarget(name: "FloatSub", dependencies: [
            "CaptionCore", "llama", "TinyASR"
        ], linkerSettings: [.unsafeFlags(["-Xlinker", tiny, "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .testTarget(name: "CaptionCoreTests", dependencies: ["CaptionCore"])
    ]
)
#endif

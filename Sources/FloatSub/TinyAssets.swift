import CaptionCore
import CryptoKit
import Foundation

enum TinyAssets {
    private static let revision = "388ffb2eb7d3ba39d9c6b39272f2d6a47b1dc454"
    private static let folder = URL.applicationSupportDirectory.appending(path: "FloatSub/TinyASR")
    private static let vad = "silero_vad.onnx"
    private static let identifier = "tinylid.bin"
    // Check the uncompressed file before committing it to the offline cache.
    private static let hashes = [
        "en-ru-uk.tzf": "78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69",
        "en-es-it-pt.tzf": "93d31b5893148bc52012611ad0075fd84d1b51eee5b32bac8fca39fa1c8afdf3",
        "ja.tzf": "a26b9d0a81371d26fd8bb53feff6488051496d9843da86a74f5838dc560b6da8",
        "zh.tzf": "77e634e6b16298862169df056b9f279dc9d4fd13f982eccc4f690c86a35e1bdd",
        "ko.tzf": "e35c44fd5da9f41daed7a7a2f18ef5cf3c00946a828de698258a28dce367dc4b",
        "yue.tzf": "a1976fee77ded43003a17bfd6c77645b264c79b3d09543e2bb07d26fa648132c",
        "fr-de.tzf": "18d414e8063fc51930fde88790432d1072043f8a23962c494371471d3cdbb4dc",
        "ar.tzf": "9d7104277ee5cb5e6e2b66ad135ea1eea841ea43b1eb4108227e1ad47bcfaf41",
        "hi-mr-ur.tzf": "8b936c34c4aa1857425c016e5e304db87419129d3509835fd539ade5ddd4a133",
        "id-ms.tzf": "6cf71c6dff66da4e56b82cba4aa1b2042674cd3da3ba599e84e9fdf9b3533b3b",
        "vi.tzf": "6c4f2ad58ad6444bae8c636c98d0ed6ef8305f266bac5769d948dcb366ade31f",
        "th-lo.tzf": "2d80ed75a6ac3e7e7bf7a584f8ec3c879e82f100e5d0a5559147623e1764a42e",
        "nl-sv-no-da-is-af.tzf": "e1e95c3cee91f2c3f812ef772588260b91312858924b791976af831baa1604be",
        "pl-cs-sk.tzf": "85fe86f3c4dd21c290d8e564def1b3c0b45c92590a39f17baf3205d16189ca84",
        "tr-az.tzf": "7026d94521e77c9a85daa14a24a5b255cb27fce9455de2bb4d1c92a3ff2cd3e6",
        "tinylid.bin": "fd4535843d26625a3267b5ca269e145007c62188da718672930bb409653e64bc",
        "silero_vad.onnx": "f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31",
    ]

    /// A network without internet can hang, so give up when nothing arrives for 10 s.
    private static let downloads: URLSession = {
        let settings = URLSessionConfiguration.default
        settings.timeoutIntervalForRequest = 10
        return URLSession(configuration: settings)
    }()

    /// Throws `MissingPack` if the pack is not cached and can't be downloaded.
    static func load(_ language: String, cachedOnly: Bool = false) async throws -> TinyDecoder {
        guard let name = SpeechPack.filename(language) else { throw CocoaError(.fileReadUnsupportedScheme) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model: URL, detector: URL
        do {
            model = try await asset(name, cachedOnly: cachedOnly)
            detector = try await asset(vad, cachedOnly: cachedOnly)
        } catch is URLError {
            throw MissingPack(language: language)
        }
        try Task.checkCancellation()
        return try TinyDecoder(model: model, vad: detector, language: language)
    }

    static func detector(cachedOnly: Bool = false) async throws -> LanguageDetector {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model = try await asset(identifier, cachedOnly: cachedOnly)
        let speech = try await asset(vad, cachedOnly: cachedOnly)
        try Task.checkCancellation()
        return try LanguageDetector(model: Data(contentsOf: model), vad: Data(contentsOf: speech))
    }

    private static func asset(_ name: String, cachedOnly: Bool) async throws -> URL {
        guard let hash = hashes[name] else { throw CocoaError(.fileReadUnknown) }
        let url = folder.appending(path: name)
        func valid(_ file: URL) -> Bool {
            guard let bytes = try? Data(contentsOf: file, options: .mappedIfSafe) else { return false }
            return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() == hash
        }
        if valid(url) { return url }
        if cachedOnly { throw CocoaError(.fileNoSuchFile) }
        let remote = URL(string: "https://raw.githubusercontent.com/dkaraush/tinyasr/\(revision)/models/\(name).gz")!
        let (archive, response) = try await downloads.download(from: remote)
        defer { try? FileManager.default.removeItem(at: archive) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let part = folder.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: part) }
        try Data().write(to: part)
        let output = try FileHandle(forWritingTo: part)
        let input = try FileHandle(forReadingFrom: archive)
        defer { try? output.close(); try? input.close() }
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        unzip.arguments = ["-dc"]
        unzip.standardInput = input
        unzip.standardOutput = output
        try unzip.run()
        unzip.waitUntilExit()
        try Task.checkCancellation()
        guard unzip.terminationStatus == 0, valid(part) else { throw URLError(.cannotDecodeContentData) }
        if rename(part.path, url.path) != 0 { throw CocoaError(.fileWriteUnknown) }
        return url
    }
}

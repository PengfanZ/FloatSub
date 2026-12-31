import CaptionCore
import CryptoKit
import Foundation
import QwenASR

/// Native MLX inference. Only the Models actor owns and calls this instance.
final class SpeechModel {
    static let directory = "Qwen3-ASR-0.6B-4bit"
    private static let revision = "313d850181767edf09f00a9c289becca70e58cd0"
    private static let assets = [
        "model.safetensors": "70c7e67e588062adce4f10796e47ad42ead51c6671eda61a0987eae38ca95ddf",
        "vocab.json": "ca10d7e9fb3ed18575dd1e277a2579c16d108e32f27439684afa0e10b1440910"
    ]

    static func cached(at folder: URL) -> Bool {
        assets.keys.allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: $0).path) }
    }

    static func download(to folder: URL) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, expected) in assets {
            let file = folder.appending(path: name)
            if FileManager.default.fileExists(atPath: file.path) { continue }
            let url = URL(string: "https://huggingface.co/mlx-community/\(directory)/resolve/\(revision)/\(name)")!
            let (temp, response) = try await URLSession.shared.download(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("Qwen download failed. Check the connection and retry.") }
            let handle = try FileHandle(forReadingFrom: temp)
            defer { try? handle.close() }
            var hash = SHA256()
            while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
                try Task.checkCancellation()
                hash.update(data: chunk)
            }
            guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == expected else {
                throw Failure("Incomplete or changed Qwen model. Retry the download.")
            }
            try FileManager.default.moveItem(at: temp, to: file)
        }
    }

    // Tokenized language names (including the leading space) for the pinned BPE.
    private static let prompts: [String: [Int32]] = [
        "zh":[8453], "en":[6364], "yue":[72366,2367], "ar":[34117], "de":[5938],
        "fr":[8585], "es":[15154], "pt":[42188], "id":[58829], "it":[14811],
        "ko":[16134], "ru":[8522], "th":[26392], "vi":[48477], "ja":[10769],
        "tr":[23734], "hi":[43980], "nl":[23234], "pl":[31984]
    ]
    private let handle: OpaquePointer
    private let pieces: [[UInt8]]

    init(folder: URL) throws {
        // Invert byte-level BPE. Decode UTF-8 only after joining the pieces.
        var bytes = [UInt32: UInt8]()
        var next: UInt32 = 256
        for byte in UInt8.min...UInt8.max {
            if (33...126).contains(byte) || (161...172).contains(byte) || byte >= 174 {
                bytes[UInt32(byte)] = byte
            } else {
                bytes[next] = byte
                next += 1
            }
        }
        let data = try Data(contentsOf: folder.appending(path: "vocab.json"))
        let vocab = try JSONDecoder().decode([String: Int].self, from: data)
        var table = [[UInt8]](repeating: [], count: 151643)
        for (word, id) in vocab where table.indices.contains(id) {
            table[id] = word.unicodeScalars.compactMap { bytes[$0.value] }
        }
        pieces = table
        guard let loaded = fs_asr_load(folder.appending(path: "model.safetensors").path) else {
            throw Failure("Qwen3-ASR unavailable.")
        }
        handle = loaded
    }

    deinit { fs_asr_free(handle) }

    func recognize(_ samples: [Float], source: String?) throws -> (text: String, language: String) {
        let language = source.flatMap { Self.prompts[$0] } ?? []
        var tokens = [Int32](repeating: 0, count: 96)
        let count = fs_asr_decode(handle, samples, Int32(samples.count), language, Int32(language.count), &tokens, 96)
        guard count >= 0 else { throw Failure("Qwen3-ASR unavailable.") }
        var result = tokens.prefix(Int(count))
        var code = source ?? "und"
        if language.isEmpty {
            guard let marker = result.firstIndex(of: 151704) else { return ("", "und") }
            let name = decode(result[..<marker]).replacingOccurrences(of: "language ", with: "")
            code = CaptionLanguage.spoken.first { $0.name == name }?.id ?? "und"
            result = result.suffix(from: marker + 1)
        }
        let line = decode(result)
        return (Phrases.isPlausible(line, for: samples) ? line : "", code)
    }

    private func decode(_ tokens: ArraySlice<Int32>) -> String {
        let bytes = tokens.flatMap { pieces.indices.contains(Int($0)) ? pieces[Int($0)] : [] }
        return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

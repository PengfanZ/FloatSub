#if os(macOS)
import Foundation
import Testing
@testable import CaptionCore

struct LocalizationTests {
    static let languages = ["zh-Hans", "zh-Hant"]
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func strings(_ language: String, _ table: String = "Localizable") throws -> [String: String] {
        let file = root.appending(path: "Resources/\(language).lproj/\(table).strings")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil)
        return try #require(plist as? [String: String])
    }

    /// Text shown in the app starts with a capital letter or a name. Other literals are identifiers, or names that stay the same.
    static func shownText() throws -> Set<String> {
        let same: Set = ["FloatSub", "FloatSubPosition", "Qwen3-4B-Q4_K_M.gguf", "%@"]
        var found = Set<String>()
        for name in ["FloatSub", "Models", "Audio", "SystemAudio"] {
            let source = try String(contentsOf: root.appending(path: "Sources/FloatSub/\(name).swift"), encoding: .utf8)
            for match in source.matches(of: #/"((?:[A-Z]|\\\()[^"\n]*)"/#) {
                found.insert(String(match.1).replacing(#/\\\((?:[^()]|\([^()]*\))*\)/#, with: "%@"))
            }
        }
        return found.subtracting(same)
    }

    @Test(arguments: languages) func everyTextIsTranslated(language: String) throws {
        let shown = try Self.shownText()
        #expect(shown.contains("Start captions") && shown.contains("Listening for %@…"))
        #expect(shown.contains("%@ isn’t downloaded yet. Connect to the internet once to get it."))
        let translated = try Self.strings(language)
        #expect(shown.subtracting(translated.keys).sorted() == [], "missing in \(language)")
        #expect(Set(translated.keys).subtracting(shown).sorted() == [], "no longer used in \(language)")
        for (key, text) in translated {
            #expect(!text.isEmpty && text.components(separatedBy: "%@").count == key.components(separatedBy: "%@").count, "\(key)")
        }
    }

    @Test(arguments: languages) func permissionRequestIsTranslated(language: String) throws {
        #expect(try Self.strings(language, "InfoPlist")["NSAudioCaptureUsageDescription"]?.isEmpty == false)
    }

    @Test func languageNamesFollowTheAppLanguage() {
        #expect(CaptionLanguage.displayName("ja", in: "zh-Hans") == "日语")
        #expect(CaptionLanguage.displayName("ja", in: "zh-Hant") == "日文")
        #expect(CaptionLanguage.displayName("zh-Hant", in: "zh-Hans") == "繁体中文")
        #expect(CaptionLanguage.displayName("ja", in: "en") == "Japanese")
        #expect(CaptionLanguage.displayName("zh-Hans", in: "en") == "Simplified Chinese (简体中文)")
    }

    @Test(arguments: [
        (["en-US", "zh-Hans-US"], "en"), (["en-GB"], "en"), (["zh-Hans-CN"], "zh-Hans"), (["zh-Hant-TW", "en"], "zh-Hant"),
        (["zh-HK"], "zh-Hant"), (["ja-JP"], "ja"), (["pt-BR"], "pt"), (["fr-CA", "en-CA"], "fr"), (["ko-KR"], "ko"),
        (["sv-SE", "de-DE"], "de"), (["sv-SE"], "en"), ([], "en")
    ]) func subtitlesStartInTheMacsLanguage(preferences: [String], expected: String) {
        #expect(CaptionLanguage.firstSubtitles(for: preferences) == expected)
    }

    /// The translation model works from English names, whatever language the app is in.
    @Test func promptsKeepEnglishNames() {
        var dialogue = Dialogue()
        let prompt = dialogue.prompt(for: "明日は東京に行きます。", source: "ja", target: .simplified)
        #expect(prompt?.contains("current Japanese subtitle into natural Simplified Chinese") == true)
    }
}
#endif

import Testing
import CaptionCore

struct TranslationPolicyTests {
    @Test func waitsForNegationAndKeepsDraftsOutOfContext() {
        var d = Dialogue()
        let pending = d.action(for: "行きます", source: "ja", target: .english, finished: false, translateDrafts: false)
        #expect(pending == .pending)
        let final = d.action(for: "行きません", source: "ja", target: .english, finished: true, translateDrafts: false)
        guard case let .translate(prompt) = final else { Issue.record("Missing final translation"); return }
        #expect(!prompt.contains("Context:"))
        #expect(prompt.contains("<|im_start|>user\n行きません<|im_end|>"))
        #expect(!prompt.contains("行きます"))
        let next = d.prompt(for: "本当です", source: "ja", target: .english)
        #expect(next?.contains("行きません") == true)
    }

    @Test func draftsAreOptionalAndIsolated() {
        var d = Dialogue()
        _ = d.prompt(for: "京都", source: "ja", target: .english)
        let draft = d.action(for: "大阪", source: "ja", target: .english, finished: false, translateDrafts: true)
        guard case let .translate(prompt) = draft else { Issue.record("Missing draft"); return }
        #expect(!prompt.contains("京都"))
        let next = d.prompt(for: "東京", source: "ja", target: .english)
        #expect(next?.contains("大阪") == false)
        #expect(next?.contains("京都") == true)
    }

    @Test func originalIsImmediate() {
        var d = Dialogue()
        for target in [nil, CaptionLanguage.english] {
            let action = d.action(for: "Hello", source: "en", target: target, finished: false, translateDrafts: false)
            #expect(action == .original)
        }
    }

    @Test func correctedSourceClearsStaleTranslation() {
        var c = Captions()
        c.hear("行きます", translating: true)
        c.translate("I will go", complete: true)
        c.hear("行きません", translating: true)
        #expect(c.translation.isEmpty)
        c.translate("I won't go", complete: true)
        c.hear("I won't go", translating: false)
        #expect(c.source.isEmpty && c.translation == "I won't go")
    }
}

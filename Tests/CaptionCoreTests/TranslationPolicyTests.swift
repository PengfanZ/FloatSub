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

    @Test func draftsTranslateByDefaultAndStayOutOfHistory() {
        var d = Dialogue()
        _ = d.prompt(for: "京都", source: "ja", target: .english)
        let draft = d.action(for: "大阪", source: "ja", target: .english, finished: false)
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

    @Test func correctedSourceAndTranslationChangeTogether() {
        var c = Captions()
        c.hear("行きます", translating: true)
        c.translate("I will go", complete: true)
        c.hear("行きません", translating: true)
        c.translate("I won", complete: false)
        #expect(c.source == "行きます" && c.translation == "I will go")
        c.translate("I won't go", complete: true)
        #expect(c.source == "行きません" && c.translation == "I won't go")
        c.hear("I won't go", translating: false)
        #expect(c.source.isEmpty && c.translation == "I won't go")
    }

    @Test func newestRevisionWinsEvenWhenShorter() {
        var c = Captions(source: "一", translation: "Number one")
        c.hear("二", translating: true)
        c.hear("三", translating: true)
        c.translate("Three", complete: true)
        #expect(c.source == "三" && c.translation == "Three")
        c.hear("三人", translating: true)
        c.translate("Three people", complete: false)
        #expect(c.source == "三人" && c.translation == "Three people")
    }

    @Test func emptyFinalAndDiscardDropPendingRevisions() {
        var c = Captions(source: "猫", translation: "Cat")
        c.hear("犬", translating: true)
        c.translate("", complete: true)
        c.finish()
        #expect(c.source == "犬" && c.translation.isEmpty)
        c.hear("鳥", translating: true)
        #expect(c.previous.isEmpty)
        c.translate("Bird", complete: true)
        c.hear("魚", translating: true)
        c.discard()
        #expect(c.isEmpty)
        c.hear("牛", translating: true)
        c.translate("Cow", complete: true)
        #expect(c.source == "牛" && c.translation == "Cow")
    }
}

import Testing
import CaptionCore

struct TranslationPolicyTests {
    @Test func waitsForNegationAndKeepsDraftsOutOfContext() {
        var d = Dialogue()
        let pending = d.action(for: "行きます", source: "ja", target: .english, finished: false, translateDrafts: false)
        #expect(pending == .pending)
        let final = d.action(for: "行きません", source: "ja", target: .english, finished: true, translateDrafts: false)
        guard case let .translate(prompt) = final else { Issue.record("Missing final translation"); return }
        #expect(!prompt.contains("Context"))
        #expect(prompt.contains("<|im_start|>user\n行きません<|im_end|>"))
        #expect(!prompt.contains("行きます"))
        d.translated("I won't go.")
        let next = d.prompt(for: "本当です", source: "ja", target: .english)
        #expect(next?.contains("行きません") == true)
    }

    @Test func draftsTranslateByDefaultAndStayOutOfHistory() {
        var d = Dialogue()
        _ = d.prompt(for: "京都", source: "ja", target: .english)
        d.translated("Kyoto")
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

    @Test func heardWordsNeverWaitForTheirTranslation() {
        var c = Captions()
        c.hear("行きます", translating: true)
        c.translate("I will go", complete: true)
        c.hear("行きません", translating: true)
        c.translate("I won", complete: false)
        #expect(c.source == "行きません" && c.translation == "I will go")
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
        // The same words heard twice still have no translation of their own.
        c.translate("Bird", complete: true)
        c.hear("馬", translating: true)
        c.hear("馬", translating: true)
        c.finish()
        #expect(c.source == "馬" && c.translation.isEmpty)
        c.hear("鳥", translating: true)
        c.translate("Bird", complete: true)
        c.hear("魚", translating: true)
        c.discard()
        #expect(c.isEmpty)
        c.hear("牛", translating: true)
        c.translate("Cow", complete: true)
        #expect(c.source == "牛" && c.translation == "Cow")
    }
}

extension TranslationPolicyTests {
    @Test func firstDraftStreamsButRevisionsNeedAgreement() {
        var c = Captions()
        c.hear("Today", translating: true)
        c.translate("今", complete: false, draftTarget: .simplified)
        #expect(c.translation == "今")
        c.translate("今天。", complete: true, draftTarget: .simplified)
        c.hear("Today is nice", translating: true)
        c.translate("今天天气不错。", complete: true, draftTarget: .simplified)
        #expect(c.translation == "今天。" && c.source == "Today is nice")
        c.hear("Today is lovely", translating: true)
        c.translate("今天天气", complete: false, draftTarget: .simplified)
        #expect(c.translation == "今天天气")
        c.translate("今天天气很好。", complete: true, draftTarget: .simplified)
        #expect(c.translation == "今天天气" && c.source == "Today is lovely")
        c.hear("Final", translating: true)
        c.translate("晴。", complete: true)
        c.finish()
        #expect(c.translation == "晴。" && c.source == "Final")
        c.hear("Next", translating: true)
        c.translate("下一句", complete: false, draftTarget: .simplified)
        #expect(c.previous == "晴。" && c.translation == "下一句")
    }

    @Test func draftAgreementRespectsWordBoundariesAndDiscard() {
        var c = Captions()
        c.translate("We", complete: true, draftTarget: .english)
        c.translate("We saw the cart.", complete: true, draftTarget: .english)
        c.translate("We saw the carpet.", complete: true, draftTarget: .english)
        #expect(c.translation == "We saw the")
        c.discard()
        c.hear("Tokyo", translating: true)
        c.translate("東京", complete: true, draftTarget: .japanese)
        c.translate("東京に行く", complete: true, draftTarget: .japanese)
        c.translate("東京に来た", complete: true, draftTarget: .japanese)
        #expect(c.translation == "東京に")
    }

    @Test func confirmedCorrectionCanReplaceALongerWrongDraft() {
        var c = Captions()
        c.translate("The wrong guess", complete: true, draftTarget: .english)
        c.translate("A red car", complete: true, draftTarget: .english)
        #expect(c.translation == "The wrong guess")
        c.translate("A red truck", complete: true, draftTarget: .english)
        #expect(c.translation == "A red")
    }

    /// What is on screen after each draft of one line.
    private func shown(_ drafts: [String], _ target: CaptionLanguage) -> [String] {
        var c = Captions()
        return drafts.enumerated().map { i, draft in
            c.hear("Draft \(i)", translating: true)
            c.translate(draft, complete: true, draftTarget: target)
            return c.translation
        }
    }

    @Test func disagreeingDraftsNeverFreezeTheLine() {
        // Japanese to English: the word order changes with nearly every draft.
        #expect(shown(["Last night.", "At the station.", "I met a friend.", "We had lunch."], .english)
            == ["Last night.", "Last night.", "I met a friend.", "I met a friend."])

        var c = Captions()
        c.hear("昨日", translating: true)
        c.translate("Last night.", complete: true, draftTarget: .english)
        c.hear("昨日、駅", translating: true)
        c.translate("At the station.", complete: true, draftTarget: .english)
        #expect(c.source == "昨日、駅" && c.translation == "Last night.")
        c.hear("昨日、駅で友達", translating: true)
        c.translate("I met a", complete: false, draftTarget: .english)
        #expect(c.translation == "Last night.")
        c.translate("I met a friend.", complete: true, draftTarget: .english)
        #expect(c.source == "昨日、駅で友達" && c.translation == "I met a friend.")
    }

    @Test func onlyADraftThatChangedNothingCountsAsHeldBack() {
        // The second draft grows the line while streaming, so the third is still filtered.
        var c = Captions()
        c.translate("We saw", complete: true, draftTarget: .english)
        c.translate("We saw the cart", complete: true, draftTarget: .english)
        c.translate("We saw the car", complete: false, draftTarget: .english)
        c.translate("We saw the car on", complete: false, draftTarget: .english)
        #expect(c.translation == "We saw the")
        c.translate("We saw the car on fire.", complete: true, draftTarget: .english)
        c.translate("We saw the van.", complete: true, draftTarget: .english)
        #expect(c.translation == "We saw the")
        // Repeating what is on screen holds nothing back.
        #expect(shown(["好吧。", "好吧！", "没事。", "好的。"], .simplified) == ["好吧。", "好吧。", "好吧。", "好的。"])
        // A new line starts afresh.
        c.finish()
        c.hear("Next", translating: true)
        c.translate("One", complete: true, draftTarget: .english)
        c.translate("Two", complete: true, draftTarget: .english)
        #expect(c.translation == "One")
    }

    @Test func draftAgreementNeverSplitsNumbersOrLatinWords() {
        #expect(shown(["价格", "价格是100美元。", "价格是150美元。"], .simplified).last == "价格是")
        #expect(shown(["他", "他生于1984年。", "他生于1998年。"], .simplified).last == "他生于")
        #expect(shown(["我", "我买了iPhone。", "我买了iPad。"], .simplified).last == "我买了")
        #expect(shown(["It", "It costs 1,000 dollars.", "It costs 1,500 dollars."], .english).last == "It costs")
        #expect(shown(["It", "It costs 1 dollar.", "It costs 1,500 dollars."], .english).last == "It costs")
        #expect(shown(["It", "It grew 3.5 percent.", "It grew 3.7 percent."], .english).last == "It grew")
        #expect(shown(["He", "He left at twenty-one.", "He left at twenty-two."], .english).last == "He left at")
        #expect(shown(["涨", "涨了5%。", "涨了5%，因为"], .simplified).last == "涨了5%")
        #expect(shown(["价格", "价格是100美元。", "价格是100美元，很贵。"], .simplified).last == "价格是100美元")
    }

    @Test func aNumberStillBeingWrittenWaits() {
        var c = Captions()
        c.translate("价格", complete: true, draftTarget: .simplified)
        c.translate("价格是100美元。", complete: true, draftTarget: .simplified)
        c.translate("价格是100", complete: false, draftTarget: .simplified)
        #expect(c.translation == "价格是")
        c.translate("价格是1000美元。", complete: true, draftTarget: .simplified)
        #expect(c.translation == "价格是")
    }
}

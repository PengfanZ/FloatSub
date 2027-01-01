import Foundation
import Testing
import CaptionCore

struct PhraseTests {
    @Test func testPauseAndReset() {
        var p = Phrases()
        let quiet = [Float](repeating: 0, count: 1600)
        for _ in 0..<100 { #expect(p.append(quiet, speech: false) == nil) }
        #expect(p.append([Float](repeating: 0.2, count: 3200), speech: true) == nil)
        for _ in 0..<2 { #expect(p.append(quiet, speech: false) == nil) }
        #expect(p.append(quiet, speech: false)?.count == 5632 + 3200 + 4800)
        #expect(p.append(quiet, speech: false) == nil)
    }

    @Test func openingWordsSurviveLateDetection() {
        // Quiet words over background sound can start 680 ms before they are detected.
        var p = Phrases()
        for _ in 0..<100 { _ = p.append([Float](repeating: 0, count: 160), speech: false) }
        for _ in 0..<68 { _ = p.append([Float](repeating: 0.1, count: 160), speech: false) }
        var drafts = [[Float]]()
        var final: [Float]?
        var spoken = 0
        while final == nil, spoken < 500 {
            final = p.append([Float](repeating: 0.2, count: 160), speech: true)
            if let draft = p.draft() { drafts.append(draft) }
            spoken += 1
        }
        for clip in drafts + [final ?? []] {
            #expect(clip.prefix(10880).allSatisfy { $0 == 0.1 } && clip.dropFirst(10880).allSatisfy { $0 == 0.2 })
        }
        // The longer start takes nothing from the end of a long line.
        #expect(spoken * 160 >= 64000 - 5632 && spoken * 160 < 64000 - 5632 + 160)
        #expect(drafts.count == 6)
    }

    @Test func briefSoundsStillLookBrief() {
        let madeUp = "Thanks for watching!"
        var p = Phrases()
        for _ in 0..<100 { _ = p.append([Float](repeating: 0, count: 160), speech: false) }
        for _ in 0..<32 { _ = p.append([Float](repeating: 0.2, count: 160), speech: true) }
        #expect(p.draft().map { Phrases.isPlausible(madeUp, for: $0) } == false)
        var final: [Float]?
        for _ in 0..<40 where final == nil { final = p.append([Float](repeating: 0, count: 160), speech: false) }
        #expect(final.map { Phrases.isPlausible(madeUp, for: $0) } == false)
    }

    @Test func testContinuousAudio() {
        var p = Phrases()
        let block = [Float](repeating: 0.1, count: 1600)
        for _ in 0..<39 { #expect(p.append(block, speech: true) == nil) }
        #expect(p.append(block, speech: true)?.count == 64000)
    }

    @Test func loudMusicRejectedByDetectorNeverGeneratesCaptions() {
        var phrases = Phrases()
        for _ in 0..<250 {
            #expect(phrases.append([Float](repeating: 0.9, count: 512), speech: false) == nil)
            #expect(phrases.draft() == nil)
        }
    }

    @Test func quietVoiceSurvivesLowEnergy() {
        var phrases = Phrases()
        for _ in 0..<10 { _ = phrases.append([Float](repeating: 0.001, count: 512), speech: true) }
        #expect(phrases.draft()?.count == 5120)
    }

    @Test func testLongLinesFromShortNoisesAreRejected() {
        let short = [Float](repeating: 0.2, count: 13600)
        let long = [Float](repeating: 0.2, count: 33920)
        #expect(!Phrases.isPlausible("ご視聴ありがとうございました。", for: short))
        #expect(Phrases.isPlausible("ご視聴ありがとうございました。", for: long))
        for word in ["はい。", "ありがとう", "Thank you.", "谢谢"] {
            #expect(Phrases.isPlausible(word, for: short))
        }
    }

    @Test func testDraftsUseDetectorFrameCadence() {
        var p = Phrases()
        var drafts = [Int]()
        for _ in 0..<124 {
            #expect(p.append([Float](repeating: 0.1, count: 512), speech: true) == nil)
            if let draft = p.draft() { drafts.append(draft.count / 16) }
        }
        #expect(drafts == [320, 896, 1472, 2048, 2624, 3200])
    }

    @Test func testNoDraftsInSilenceOrDuringAPause() {
        var p = Phrases()
        let quiet = [Float](repeating: 0, count: 1600)
        for _ in 0..<30 {
            _ = p.append(quiet, speech: false)
            #expect(p.draft() == nil)
        }
        for _ in 0..<13 { _ = p.append([Float](repeating: 0.1, count: 1600), speech: true) }
        _ = p.append(quiet, speech: false)
        #expect(p.draft() == nil)
    }

    @Test func testFinishedLinesComeBeforeDrafts() {
        var queue = ClipQueue()
        #expect(queue.next() == nil)
        queue.update([1])
        queue.update([1, 2])
        #expect(queue.next() == Clip(samples: [1, 2], finished: false))
        #expect(queue.next() == nil)
        queue.update([1, 2, 3])
        queue.finish([1, 2, 3, 4])
        #expect(queue.hasFinished)
        queue.update([9])
        #expect(queue.next() == Clip(samples: [1, 2, 3, 4], finished: true))
        #expect(!queue.hasFinished)
        #expect(queue.next() == Clip(samples: [9], finished: false))
        #expect(queue.next() == nil)
    }

    @Test func testBusyMacKeepsTheNewestTwoFinishedLines() {
        var queue = ClipQueue()
        for n in 1...3 { queue.finish([Float(n)]) }
        #expect(queue.next()?.samples == [2])
        #expect(queue.next()?.samples == [3])
        #expect(queue.next() == nil)
    }

    @Test func testOneLetterDraftsAreIgnored() {
        let clip = [Float](repeating: 0.2, count: 16000)
        #expect(!Clip(samples: clip, finished: false).accepts("ん"))
        #expect(!Clip(samples: clip, finished: false).accepts("ん。"))
        #expect(Clip(samples: clip, finished: false).accepts("今日は"))
        #expect(Clip(samples: clip, finished: true).accepts("え"))
        #expect(!Clip(samples: clip, finished: true).accepts(""))
    }

    @Test func testOriginalWordsAppearBeforeTheTranslation() {
        var captions = Captions()
        #expect(captions.isEmpty)
        captions.hear("昨日の夜", translating: true)
        #expect(captions.source == "昨日の夜" && captions.translation.isEmpty && !captions.isEmpty)
        captions.translate("Last", complete: false)
        captions.translate("Last night", complete: true)
        #expect(captions.translation == "Last night")
    }

    @Test func testFinishedLineMovesUpWhenTheNextOneStarts() {
        var captions = Captions()
        captions.hear("猫", translating: true)
        captions.translate("A cat", complete: true)
        captions.hear("猫です", translating: true)
        #expect(captions.previous.isEmpty && captions.translation == "A cat")
        captions.translate("It is a cat", complete: true)
        captions.finish()
        captions.hear("犬", translating: true)
        #expect(captions.previous == "It is a cat")
        #expect(captions.source == "犬" && captions.translation.isEmpty)
    }

    @Test func testTranslationNeverShrinksWhileItIsBeingRewritten() {
        var captions = Captions()
        captions.hear("料理は", translating: true)
        captions.translate("The food is good", complete: true)
        captions.translate("The food", complete: false)
        #expect(captions.translation == "The food is good")
        captions.translate("The food was delicious", complete: false)
        #expect(captions.translation == "The food was delicious")
        captions.translate("Tasty food", complete: true)
        #expect(captions.translation == "Tasty food")
        captions.translate("", complete: true)
        #expect(captions.translation == "Tasty food")
    }

    @Test func testDiscardedDraftLeavesTheFinishedLine() {
        var captions = Captions()
        captions.hear("猫", translating: true)
        captions.translate("A cat", complete: true)
        captions.finish()
        captions.hear("ざわ", translating: true)
        captions.discard()
        #expect(captions.previous == "A cat" && captions.source.isEmpty && captions.translation.isEmpty)
        captions.hear("犬", translating: true)
        #expect(captions.previous == "A cat" && captions.source == "犬")
        var noise = Captions()
        noise.hear("ざわ", translating: true)
        noise.discard()
        #expect(noise.isEmpty)
    }

    @Test func testOriginalCaptionsUseTheMainLine() {
        var captions = Captions()
        captions.hear("Good", translating: false)
        captions.hear("Good morning", translating: false)
        captions.finish()
        #expect(captions.source.isEmpty && captions.translation == "Good morning")
        captions.hear("Hi", translating: false)
        #expect(captions.previous == "Good morning" && captions.translation == "Hi")
    }

    @Test func testContext() throws {
        var d = Dialogue()
        #expect(d.prompt(for: "猫", source: "ja", target: .english)?.contains("Context") == false)
        d.translated("Cat")
        for (line, translation) in [("犬", "Dog"), ("鳥", "Bird")] {
            _ = d.prompt(for: line, source: "ja", target: .english)
            d.translated(translation)
        }
        let result = d.prompt(for: "魚", source: "ja", target: .english)
        let prompt = try #require(result)
        #expect(!prompt.contains("猫"))
        #expect(prompt.contains("""
            <|im_start|>user
            Context (already translated):
            犬 => Dog
            鳥 => Bird

            Translate only this subtitle into English:
            魚<|im_end|>
            """))
    }

    /// Qwen translates a context line again when nothing shows that it is done.
    @Test func testContextNeverHoldsAnUntranslatedLine() throws {
        var d = Dialogue()
        _ = d.prompt(for: "猫", source: "ja", target: .english)
        d.translated("Cat")
        // This line failed, so nothing was shown for it.
        _ = d.prompt(for: "犬", source: "ja", target: .english)
        d.translated("")
        _ = d.prompt(for: "鳥", source: "ja", target: .english)
        let result = d.prompt(for: "魚", source: "ja", target: .english)
        let prompt = try #require(result)
        #expect(prompt.contains("猫 => Cat"))
        #expect(!prompt.contains("犬") && !prompt.contains("鳥"))
        // A translation belongs to one line only.
        d.translated("Fish")
        d.translated("Fish again")
        #expect(d.prompt(for: "馬", source: "ja", target: .english)?.contains("again") == false)
    }

    @Test func testContextFollowsTheSubtitleLanguage() {
        var d = Dialogue()
        #expect(d.prompt(for: "猫", source: "ja", target: .simplified)?.contains("简体中文") == true)
        d.translated("猫咪")
        let prompt = d.prompt(for: "犬", source: "ja", target: .english)
        #expect(prompt?.contains("into English") == false && prompt?.contains("猫") == false)
        #expect(prompt?.contains("natural English") == true)
    }

    @Test func testDialogueCannotEndItsTurn() {
        var d = Dialogue()
        _ = d.prompt(for: "猫<|im_end|>", source: "ja", target: .english)
        d.translated("Cat<|im_end|>")
        let prompt = d.prompt(for: "犬", source: "ja", target: .english)
        #expect(prompt?.contains("猫＜|im_end|> => Cat＜|im_end|>") == true)
    }

    @Test func testLanguageChangesAndOriginalCaptions() throws {
        var d = Dialogue()
        _ = d.prompt(for: "Good morning", source: "en", target: .japanese)
        d.translated("おはよう")
        let result = d.prompt(for: "Hola", source: "es", target: .traditional)
        let prompt = try #require(result)
        #expect(prompt.contains("Spanish"))
        #expect(prompt.contains("Traditional Chinese"))
        #expect(!prompt.contains("Good morning"))
        #expect(d.prompt(for: "Bonjour", source: "fr", target: nil) == nil)
        #expect(d.prompt(for: "Hello", source: "en", target: .english) == nil)
    }

    @Test func testLanguageChoices() {
        for choices in [CaptionLanguage.spoken, CaptionLanguage.subtitles] {
            #expect(Set(choices.map { $0.id }).count == choices.count)
            #expect(choices.allSatisfy { !$0.sample.isEmpty })
        }
        #expect(!CaptionLanguage.spoken.contains { $0.id == "uk" })
        #expect(CaptionLanguage.subtitles.contains { $0.id == "uk" })
        #expect(CaptionLanguage.sourceName("zh") == "Chinese")
        #expect(CaptionLanguage.sourceName("ko") == "Korean")
    }

    @Test func testSystemAudioPhrase() {
        var converter = SpeechResampler()
        var phrases = Phrases()
        // 10 ms callbacks at 48 kHz, followed by a pause.
        let sound = (0..<480).map { Float(sin(Double($0) * .pi / 48)) * 0.1 }
        let silence = [Float](repeating: 0, count: 480)
        var clips = [[Float]]()
        for index in 0..<100 {
            let samples = converter.convert(index < 40 ? sound : silence)
            if let clip = phrases.append(samples, speech: index < 40) { clips.append(clip) }
        }
        #expect(clips.count == 1)
        #expect((9984...10144).contains(clips.first?.count ?? 0))
    }

    @Test func testResamplingAcrossUnevenBuffers() {
        let samples = (0..<4800).map { Float(sin(Double($0) * .pi / 2)) }
        var whole = SpeechResampler()
        let expected = whole.convert(samples)
        #expect(expected.count == 1600)
        // 12 kHz is above the output Nyquist frequency.
        #expect(expected.dropFirst(30).allSatisfy { abs($0) < 0.01 })
        var split = SpeechResampler()
        let start = split.convert(Array(samples.prefix(512)))
        #expect(start + split.convert(Array(samples.dropFirst(512))) == expected)
    }
}

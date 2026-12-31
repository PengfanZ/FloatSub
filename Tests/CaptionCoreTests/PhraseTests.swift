import Foundation
import Testing
import CaptionCore

struct PhraseTests {
    @Test func testPauseAndReset() {
        var p = Phrases()
        let quiet = [Float](repeating: 0, count: 1600)
        for _ in 0..<100 { #expect(p.append(quiet) == nil) }
        #expect(p.append([Float](repeating: 0.2, count: 3200)) == nil)
        for _ in 0..<3 { #expect(p.append(quiet) == nil) }
        #expect(p.append(quiet)?.count == 12000)
        #expect(p.append(quiet) == nil)
    }

    @Test func testContinuousAudio() {
        var p = Phrases()
        let block = [Float](repeating: 0.1, count: 1600)
        for _ in 0..<39 { #expect(p.append(block) == nil) }
        #expect(p.append(block)?.count == 64000)
    }

    @Test func testShortClipsAreLongEnoughToRecognize() {
        let word = [Float](repeating: 0.2, count: 9440)
        let clip = Phrases.padded(word)
        // WhisperKit skips clips of one second or less, and rescans leftovers longer than that.
        #expect(clip.count > 16000 && clip.count < 32000)
        #expect(Array(clip.prefix(word.count)) == word)
        #expect(clip.dropFirst(word.count).allSatisfy { $0 == 0 })
        #expect(Phrases.padded([Float](repeating: 0.2, count: 16000)).count > 16000)
    }

    @Test func testLongerClipsAreNotPadded() {
        let line = [Float](repeating: 0.2, count: 33920)
        #expect(Phrases.padded(line) == line)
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

    @Test func testDraftsContinueUntilTheLastSecondOfContinuousSpeech() {
        var p = Phrases()
        let block = [Float](repeating: 0.1, count: 1600)
        var drafts = [Int]()
        for _ in 0..<39 {
            #expect(p.append(block) == nil)
            if let draft = p.draft() { drafts.append(draft.count) }
        }
        // None in the last stretch before the four-second limit: the finished line is about to replace it.
        #expect(drafts == [6400, 22400, 44800])
    }

    @Test func testNoDraftsInSilenceOrDuringAPause() {
        var p = Phrases()
        let quiet = [Float](repeating: 0, count: 1600)
        for _ in 0..<30 {
            _ = p.append(quiet)
            #expect(p.draft() == nil)
        }
        for _ in 0..<13 { _ = p.append([Float](repeating: 0.1, count: 1600)) }
        _ = p.append(quiet)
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
        #expect(d.prompt(for: "猫", source: "ja", target: .simplified)?.contains("简体中文") == true)
        _ = d.prompt(for: "犬", source: "ja", target: .simplified)
        _ = d.prompt(for: "鳥", source: "ja", target: .simplified)
        let result = d.prompt(for: "魚", source: "ja", target: .english)
        let prompt = try #require(result)
        #expect(!prompt.contains("猫"))
        #expect(prompt.contains("犬 / 鳥"))
        #expect(prompt.contains("English"))
    }

    @Test func testLanguageChangesAndOriginalCaptions() throws {
        var d = Dialogue()
        _ = d.prompt(for: "Good morning", source: "en", target: .japanese)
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
            if let clip = phrases.append(samples) { clips.append(clip) }
        }
        #expect(clips.count == 1)
        #expect((12000...12160).contains(clips.first?.count ?? 0))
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

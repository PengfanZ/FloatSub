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

    @Test func testContext() {
        var d = Dialogue()
        #expect(d.prompt(for: "猫", english: false).contains("简体中文"))
        _ = d.prompt(for: "犬", english: false)
        _ = d.prompt(for: "鳥", english: false)
        let prompt = d.prompt(for: "魚", english: true)
        #expect(!prompt.contains("猫"))
        #expect(prompt.contains("犬 / 鳥"))
        #expect(prompt.contains("English"))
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

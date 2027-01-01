import Testing
import CaptionCore

struct LanguageDetectionTests {
    /// Appends 32 ms detector frames and returns the audio of every check that came due.
    private func play(_ seconds: Double, speech: Bool, into detection: inout LanguageDetection) -> [[Float]] {
        (0..<Int((seconds * 16000 / 512).rounded())).compactMap { _ in
            detection.append([Float](repeating: speech ? 0.1 : 0, count: 512), speech: speech)
        }
    }

    @Test func waitsForTwoSecondsOfSpeech() {
        var detection = LanguageDetection()
        #expect(play(1.9, speech: true, into: &detection).isEmpty)
        #expect(play(5, speech: false, into: &detection).isEmpty)
        #expect(!play(0.2, speech: true, into: &detection).isEmpty)
    }

    @Test func checksHearAllSpeechButNotLongPauses() {
        var detection = LanguageDetection()
        _ = play(60, speech: false, into: &detection)
        _ = play(1, speech: true, into: &detection)
        _ = play(60, speech: false, into: &detection)
        let audio = play(1.1, speech: true, into: &detection).first ?? []
        #expect(audio.filter { $0 > 0 }.count >= 32000)
        // Up to 640 ms of each pause stays, so words keep their edges.
        #expect(audio.count <= 32000 + 512 + 2 * 10240)
        #expect(audio.first == 0)
    }

    @Test func choosesAtEightyPercent() {
        var detection = LanguageDetection()
        _ = play(2, speech: true, into: &detection)
        #expect(detection.hear(("ja", 0.8)) == "ja")
        #expect(detection.language == "ja")
    }

    @Test func listensLongerWhenUnsureThenTakesTheBestGuess() {
        var detection = LanguageDetection()
        #expect(play(2, speech: true, into: &detection).count == 1)
        #expect(detection.hear(("yue", 0.79)) == nil)
        #expect(play(1.9, speech: true, into: &detection).isEmpty)
        #expect(play(0.1, speech: true, into: &detection).first.map { $0.count >= 64000 } == true)
        #expect(detection.hear(("yue", 0.5)) == nil)
        #expect(play(3.9, speech: true, into: &detection).isEmpty)
        #expect(play(0.1, speech: true, into: &detection).count == 1)
        #expect(detection.hear(("yue", 0.3)) == "yue")
    }

    @Test func soundWithoutSpeechStartsOver() {
        var detection = LanguageDetection()
        _ = play(2, speech: true, into: &detection)
        #expect(detection.hear(nil) == nil)
        #expect(play(1.9, speech: true, into: &detection).isEmpty)
        #expect(play(0.2, speech: true, into: &detection).first?.count == 32256)
    }

    @Test func switchesWhenChecksInARowAddUpToCertainty() {
        var detection = LanguageDetection()
        func check(_ guess: (String, Float)?) -> String? {
            #expect(play(4, speech: true, into: &detection).count == 1)
            return detection.hear(guess)
        }
        _ = play(2, speech: true, into: &detection)
        #expect(detection.hear(("ja", 0.9)) == "ja")
        // One check is never enough, and another language or silence starts the count again.
        for interruption in [("ja", 0.3), ("fr", 0.3), nil] as [(String, Float)?] {
            #expect(check(("en", 1)) == nil)
            #expect(check(interruption) == nil)
        }
        #expect(detection.language == "ja")
        // Confidence swings between checks of the same speech.
        #expect(check(("es", 0.25)) == nil)
        #expect(check(("es", 0.5)) == nil)
        #expect(check(("es", 0.25)) == "es")
        #expect(detection.language == "es")
        #expect(check(("es", 0.9)) == nil)
    }

    @Test func laterChecksHearOnlyRecentSpeech() {
        var detection = LanguageDetection()
        _ = play(2, speech: true, into: &detection)
        _ = detection.hear(("ja", 0.9))
        for _ in 0..<3 {
            #expect(play(4, speech: true, into: &detection).first.map { (64000..<70000).contains($0.count) } == true)
            _ = detection.hear(("ja", 0.9))
        }
    }
}

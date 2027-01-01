import Testing
import CaptionCore

struct LanguageDetectionTests {
    private func play(_ seconds: Double, speech: Bool, into detection: inout LanguageDetection) -> [[Float]] {
        (0..<Int((seconds * 16000 / 512).rounded())).compactMap { _ in
            detection.append([Float](repeating: speech ? 0.1 : 0, count: 512), speech: speech)
        }
    }

    @Test func firstCheckAtOneSecond() {
        var d = LanguageDetection()
        #expect(play(0.9, speech: true, into: &d).isEmpty)
        let checks = play(0.2, speech: true, into: &d)
        #expect(!checks.isEmpty)
    }

    @Test func secondCheckAtTwoSeconds() {
        var d = LanguageDetection()
        let first = play(1.1, speech: true, into: &d)
        #expect(first.count == 1)
        _ = d.hear(("en", 0.5))
        #expect(play(0.8, speech: true, into: &d).isEmpty)
        let second = play(0.2, speech: true, into: &d)
        #expect(second.count == 1)
    }

    @Test func oneSecondIsNotEnoughWithoutHistory() {
        var d = LanguageDetection(seed: "en")
        _ = play(1.1, speech: true, into: &d)
        #expect(d.hear(("ja", 0.99)) == nil)
        #expect(d.uncertain)
        _ = play(1, speech: true, into: &d)
        #expect(d.hear(("ja", 0.90)) == "ja")
        #expect(d.language == "ja")
        #expect(!d.uncertain)
    }

    @Test func acceptsAtExactThreshold() {
        var d = LanguageDetection()
        _ = play(2.1, speech: true, into: &d)
        #expect(d.hear(("zh", 0.65)) == "zh")
        #expect(d.language == "zh")
    }

    @Test func rejectsJustBelowThreshold() {
        var d = LanguageDetection()
        _ = play(2.1, speech: true, into: &d)
        #expect(d.hear(("zh", 0.64)) == nil)
        #expect(d.language == nil)
    }

    /// Plays one phrase with a check after 1 s, or after 1 and 2 s, then a pause.
    private func phrase(_ guesses: (String, Float)..., into d: inout LanguageDetection) -> [String?] {
        let heard = guesses.map { guess in
            #expect(play(1.02, speech: true, into: &d).count == 1)
            return d.hear((language: guess.0, probability: guess.1))
        }
        _ = play(0.3, speech: false, into: &d)
        return heard
    }

    @Test func twoChecksOfOnePhraseSwitchLanguage() {
        var d = LanguageDetection()
        d.restore("ja")
        #expect(phrase(("es", 0.70), ("es", 0.85), into: &d) == [nil, "es"])
    }

    @Test func nearCertainCheckSwitchesAfterTwoSeconds() {
        var d = LanguageDetection()
        d.restore("ja")
        #expect(phrase(("es", 0.99), into: &d) == [nil])
        d.restore("ja")
        #expect(phrase(("fr", 0.30), ("es", 0.95), into: &d) == [nil, "es"])
    }

    @Test func phrasesThatAgreeSwitchLanguage() {
        var d = LanguageDetection()
        d.restore("ja")
        #expect(phrase(("es", 0.60), into: &d) == [nil])
        #expect(phrase(("es", 0.60), into: &d) == [nil])
        #expect(phrase(("es", 0.60), into: &d) == ["es"])
    }

    /// Checks of one phrase hear the same words again, so they are not separate evidence.
    @Test func onePhraseCountsOnce() {
        var d = LanguageDetection()
        d.restore("ja")
        #expect(phrase(("es", 0.60), ("es", 0.60), into: &d) == [nil, nil])
        #expect(phrase(("es", 0.60), into: &d) == [nil])
        #expect(d.language == "ja")
    }

    @Test func hearingTheActiveLanguageClearsTheRival() {
        var d = LanguageDetection()
        d.restore("ja")
        #expect(phrase(("es", 0.90), into: &d) == [nil])
        #expect(phrase(("ja", 0.40), into: &d) == [nil])
        #expect(phrase(("es", 0.90), into: &d) == [nil])
        #expect(phrase(("fr", 0.90), into: &d) == [nil])
        #expect(phrase(("es", 0.90), into: &d) == [nil])
        #expect(d.language == "ja")
    }

    @Test func consistentPairMustSumToThreshold() {
        var d = LanguageDetection()
        d.restore("ja")
        #expect(phrase(("fr", 0.70), ("fr", 0.79), into: &d) == [nil, nil])
        #expect(d.language == "ja")
    }

    @Test func pauseResetsEvidenceButKeepsLanguage() {
        var d = LanguageDetection()
        d.restore("ja")
        #expect(d.language == "ja")
        // Pause long enough to trigger reset (>= 3584 samples = ~224 ms)
        _ = play(0.3, speech: false, into: &d)
        // After pause, voiced resets so next check is at 1s again
        #expect(play(0.9, speech: true, into: &d).isEmpty)
        let checks = play(0.2, speech: true, into: &d)
        #expect(!checks.isEmpty)
        #expect(d.language == "ja")
        #expect(!d.uncertain)
    }

    @Test func pauseDoesNotResetWhenNoLanguageSet() {
        var d = LanguageDetection()
        _ = play(1.1, speech: true, into: &d)
        _ = d.hear(("en", 0.5))
        // No language accepted yet; pause should not reset
        _ = play(0.3, speech: false, into: &d)
        // voiced continues from before
        let checks = play(1, speech: true, into: &d)
        #expect(checks.count == 1)
    }

    @Test func interruptionBreaksConsistentChain() {
        var d = LanguageDetection()
        d.restore("ja")
        // First "en" guess
        _ = play(1, speech: true, into: &d)
        #expect(d.hear(("en", 0.50)) == nil)
        // Interrupted by different language
        _ = play(2, speech: true, into: &d)
        #expect(d.hear(("fr", 0.30)) == nil)
        // "en" again but chain broken
        _ = play(2, speech: true, into: &d)
        #expect(d.hear(("en", 0.50)) == nil)
        #expect(d.language == "ja")
    }

    @Test func nilGuessBreaksConsistentChain() {
        var d = LanguageDetection()
        d.restore("ja")
        _ = play(1, speech: true, into: &d)
        #expect(d.hear(("en", 0.50)) == nil)
        _ = play(2, speech: true, into: &d)
        #expect(d.hear(nil) == nil)
        _ = play(2, speech: true, into: &d)
        #expect(d.hear(("en", 0.50)) == nil)
        #expect(d.language == "ja")
    }

    @Test func sameLanguageGuessConfirmsDoesNotSwitch() {
        var d = LanguageDetection()
        d.restore("ja")
        _ = play(1, speech: true, into: &d)
        #expect(d.hear(("ja", 0.60)) == nil)
        #expect(d.language == "ja")
        #expect(!d.uncertain)
    }

    @Test func restoreOverridesCurrentLanguage() {
        var d = LanguageDetection()
        d.restore("ja")
        d.restore("en")
        #expect(d.language == "en")
        #expect(!d.uncertain)
    }

    @Test func restoreToNilClearsLanguage() {
        var d = LanguageDetection()
        d.restore("ja")
        d.restore(nil)
        #expect(d.language == nil)
        #expect(d.uncertain)
    }

    @Test func restoreResetsEvidenceSoNextCheckIsAtOneSecond() {
        var d = LanguageDetection()
        d.restore("ja")
        d.restore("en")
        #expect(play(0.9, speech: true, into: &d).isEmpty)
        let checks = play(0.2, speech: true, into: &d)
        #expect(!checks.isEmpty)
    }

    @Test func weakGuessDoesNotSetLanguage() {
        var d = LanguageDetection()
        _ = play(1.1, speech: true, into: &d)
        #expect(d.hear(("ko", 0.20)) == nil)
        #expect(d.language == nil)
        #expect(d.uncertain)
    }

    @Test func moderateGuessMarksUncertainButDoesNotAccept() {
        var d = LanguageDetection()
        _ = play(1.1, speech: true, into: &d)
        #expect(d.hear(("ko", 0.50)) == nil)
        #expect(d.language == nil)
        #expect(d.uncertain)
    }

    @Test func matchingHistoryNeedsEvidence() {
        var d = LanguageDetection(seed: "en")
        #expect(d.uncertain)
        _ = play(1.1, speech: true, into: &d)
        #expect(d.hear(("en", 0.48)) == "en")
    }

    @Test func fallbackAtFourSeconds() {
        var d = LanguageDetection(seed: "ja")
        for seconds in [1.1, 1.0, 2.0] {
            #expect(play(seconds, speech: true, into: &d).count == 1)
            let choice = d.hear(("en", 0.28))
            #expect(choice == (seconds == 2 ? "en" : nil))
        }
    }

    @Test func pausesAreBoundedBeforeConfirmation() {
        var d = LanguageDetection()
        _ = play(60, speech: false, into: &d)
        _ = play(0.5, speech: true, into: &d)
        _ = play(60, speech: false, into: &d)
        let audio = play(0.6, speech: true, into: &d).first ?? []
        #expect(audio.filter { $0 > 0 }.count >= 16000)
        #expect(audio.count <= 16000 + 512 + 2 * 5120)
    }

    @Test func laterChecksHearOnlyRecentSpeech() {
        var d = LanguageDetection()
        d.restore("ja")
        for _ in 0..<3 {
            for seconds in [1.0, 1.0, 2.0] {
                let frames = play(seconds + 0.02, speech: true, into: &d)
                #expect(frames.count == 1)
                #expect((frames.first?.count ?? 0) <= 64000 + 512)
                #expect(d.hear(("ja", 0.9)) == nil)
            }
        }
    }

    @Test func strongRivalOverridesHistory() {
        var d = LanguageDetection(seed: "en")
        _ = play(2.1, speech: true, into: &d)
        #expect(d.hear(("ja", 0.94)) == "ja")
        _ = play(1.1, speech: true, into: &d)
        #expect(d.hear(("en", 0.38)) == nil)
        #expect(d.uncertain)
        #expect(d.language == "ja")
    }
}

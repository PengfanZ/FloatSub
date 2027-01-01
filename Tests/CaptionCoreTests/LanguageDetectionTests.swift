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

    @Test func acceptsHighConfidenceEarly() {
        var d = LanguageDetection()
        _ = play(1.1, speech: true, into: &d)
        #expect(d.hear(("ja", 0.90)) == "ja")
        #expect(d.language == "ja")
        #expect(!d.uncertain)
    }

    @Test func acceptsAtExactThreshold() {
        var d = LanguageDetection()
        _ = play(1.1, speech: true, into: &d)
        #expect(d.hear(("zh", 0.88)) == "zh")
        #expect(d.language == "zh")
    }

    @Test func rejectsJustBelowThreshold() {
        var d = LanguageDetection()
        _ = play(1.1, speech: true, into: &d)
        #expect(d.hear(("zh", 0.87)) == nil)
        #expect(d.language == nil)
    }

    @Test func twoConsistentGuessesSwitchLanguage() {
        var d = LanguageDetection()
        _ = play(1.1, speech: true, into: &d)
        _ = d.hear(("ja", 0.95))
        // Now active language is ja. Two consistent "es" guesses should switch.
        _ = play(1, speech: true, into: &d)
        #expect(d.hear(("es", 0.45)) == nil)
        _ = play(1, speech: true, into: &d)
        #expect(d.hear(("es", 0.45)) == "es")
        #expect(d.language == "es")
    }

    @Test func consistentPairMustSumToThreshold() {
        var d = LanguageDetection()
        _ = play(1.1, speech: true, into: &d)
        _ = d.hear(("ja", 0.95))
        _ = play(1, speech: true, into: &d)
        #expect(d.hear(("fr", 0.40)) == nil)
        _ = play(2, speech: true, into: &d)
        // 0.40 + 0.40 = 0.80 < 0.85, not enough
        #expect(d.hear(("fr", 0.40)) == nil)
        #expect(d.language == "ja")
    }

    @Test func pauseResetsEvidenceButKeepsLanguage() {
        var d = LanguageDetection()
        _ = play(1.1, speech: true, into: &d)
        _ = d.hear(("ja", 0.90))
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
        _ = play(1.1, speech: true, into: &d)
        _ = d.hear(("ja", 0.90))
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
        _ = play(1.1, speech: true, into: &d)
        _ = d.hear(("ja", 0.90))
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
        _ = play(1.1, speech: true, into: &d)
        _ = d.hear(("ja", 0.90))
        _ = play(1, speech: true, into: &d)
        #expect(d.hear(("ja", 0.60)) == nil)
        #expect(d.language == "ja")
        #expect(!d.uncertain)
    }

    @Test func restoreOverridesCurrentLanguage() {
        var d = LanguageDetection()
        _ = play(1.1, speech: true, into: &d)
        _ = d.hear(("ja", 0.90))
        d.restore("en")
        #expect(d.language == "en")
        #expect(!d.uncertain)
    }

    @Test func restoreToNilClearsLanguage() {
        var d = LanguageDetection()
        _ = play(1.1, speech: true, into: &d)
        _ = d.hear(("ja", 0.90))
        d.restore(nil)
        #expect(d.language == nil)
        #expect(d.uncertain)
    }

    @Test func restoreResetsEvidenceSoNextCheckIsAtOneSecond() {
        var d = LanguageDetection()
        _ = play(1.1, speech: true, into: &d)
        _ = d.hear(("ja", 0.90))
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
        _ = play(1.1, speech: true, into: &d)
        #expect(d.hear(("ja", 0.94)) == "ja")
        _ = play(1.1, speech: true, into: &d)
        #expect(d.hear(("en", 0.38)) == nil)
        #expect(d.uncertain)
        #expect(d.language == "ja")
    }
}

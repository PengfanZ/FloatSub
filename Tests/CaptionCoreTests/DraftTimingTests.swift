import Testing
import CaptionCore

struct DraftTimingTests {
    private let speech = [Float](repeating: 0.1, count: 160)
    private let silence = [Float](repeating: 0, count: 160)

    @Test func retainedSilenceDoesNotAdvanceTheDraft() {
        var phrases = Phrases()
        for _ in 0..<100 { _ = phrases.append(silence) }
        for _ in 0..<39 {
            _ = phrases.append(speech)
            #expect(phrases.draft() == nil)
        }
        _ = phrases.append(speech)
        #expect(phrases.draft()?.count == 2400 + 6400)
        #expect(phrases.draft() == nil)
    }

    @Test func pausesCannotTurnBriefNoiseIntoEarlyText() {
        var phrases = Phrases()
        for block in [speech] + Array(repeating: silence, count: 30) + Array(repeating: speech, count: 10) {
            _ = phrases.append(block)
            #expect(phrases.draft() == nil)
        }
    }

    @Test func theNextPhraseGetsItsOwnDraftAndFinalAudioIsUnchanged() {
        var p = Phrases()
        for _ in 0..<2 {
            for _ in 0..<40 { _ = p.append(speech) }
            #expect(p.draft()?.count == 6400)
            for _ in 0..<34 { _ = p.append(silence) }
            let final = p.append(silence)
            #expect(final?.count == 6400 + 5600)
            #expect(p.draft() == nil)
        }
    }
}

import Testing
import CaptionCore

struct DraftTimingTests {
    private let speech = [Float](repeating: 0.1, count: 160)
    private let silence = [Float](repeating: 0, count: 160)

    @Test func retainedSilenceDoesNotAdvanceTheDraft() {
        var phrases = Phrases()
        for _ in 0..<100 { _ = phrases.append(silence, speech: false) }
        for _ in 0..<31 {
            _ = phrases.append(speech, speech: true)
            #expect(phrases.draft() == nil)
        }
        _ = phrases.append(speech, speech: true)
        #expect(phrases.draft()?.count == 10880 + 5120)
        #expect(phrases.draft() == nil)
    }

    @Test func onlyWaitingDraftsExpire() {
        var queue = ClipQueue()
        let start = ContinuousClock.now
        queue.finish([1])
        queue.update([2], now: start)
        let later = start.advanced(by: .milliseconds(400))
        #expect(queue.next(now: later) == Clip(samples: [1], finished: true))
        #expect(queue.next(now: later) == nil)
        queue.update([2, 3], now: later)
        #expect(queue.next(now: later) == Clip(samples: [2, 3], finished: false))
    }

    @Test func delayedRefreshDoesNotCrowdTheFinalLine() {
        var phrases = Phrases()
        var drafts = [Int]()
        for tick in 1...400 {
            let paused = (88..<108).contains(tick)
            let final = phrases.append(paused ? silence : speech, speech: !paused)
            if phrases.draft() != nil { drafts.append(tick) }
            if tick == 400 { #expect(final?.count == 64000) }
        }
        #expect(drafts == [32, 108, 166, 224, 282, 340])
    }

    @Test func pausesCannotTurnBriefNoiseIntoEarlyText() {
        var phrases = Phrases()
        for block in [speech] + Array(repeating: silence, count: 19) + Array(repeating: speech, count: 10) {
            _ = phrases.append(block, speech: block == speech)
            #expect(phrases.draft() == nil)
        }
    }

    @Test func theNextPhraseGetsItsOwnDraftAndFinalAudioIsUnchanged() {
        var p = Phrases()
        for lead in [0, 2560] {
            for _ in 0..<40 { _ = p.append(speech, speech: true) }
            #expect(p.draft()?.count == lead + 6400)
            for _ in 0..<22 { _ = p.append(silence, speech: false) }
            let final = p.append(silence, speech: false)
            #expect(final?.count == lead + 6400 + 3680)
            #expect(p.draft() == nil)
        }
    }
}

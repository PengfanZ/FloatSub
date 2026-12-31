import Testing
import CaptionCore

struct CaptionPipelineTests {
    private actor Reader {
        var calls = 0
        let started = AsyncStream<Int>.makeStream()

        func next() -> Int? {
            calls += 1
            started.continuation.yield(calls)
            return calls <= 3 ? calls : nil
        }
    }

    @MainActor
    @Test(.timeLimit(.minutes(1)))
    func recognitionOverlapsOrderedPresentationByOneLine() async throws {
        let reader = Reader()
        var starts = reader.started.stream.makeAsyncIterator()
        var displayed = [Int]()
        try await CaptionPipeline.run(recognize: { await reader.next() }) { line in
            // Hold this presentation until recognition of the next line starts.
            if line == 1 { #expect(await starts.next() == 1) }
            #expect(await starts.next() == line + 1)
            #expect(await reader.calls == line + 1)
            displayed.append(line)
        }
        #expect(displayed == [1, 2, 3])
    }

    @MainActor
    @Test(.timeLimit(.minutes(1)))
    func presentationFailureCancelsRecognition() async throws {
        enum Stop: Error { case failed }
        let reader = Reader()
        var starts = reader.started.stream.makeAsyncIterator()
        do {
            try await CaptionPipeline.run(recognize: {
                let line = await reader.next()
                if line == 2 { try await Task.sleep(for: .seconds(90)) }
                return line
            }) { _ in
                _ = await starts.next()
                _ = await starts.next()
                throw Stop.failed
            }
            Issue.record("Expected a presentation error")
        } catch Stop.failed {
            #expect(await reader.calls == 2)
        }
    }

    @Test(arguments: [true, false])
    func onlyBlankPhrasesRetryEarly(recognized: Bool) {
        let block = [Float](repeating: 0.1, count: 160)
        var phrases = Phrases()
        var drafts = [Int]()
        for tick in 1...400 {
            let final = phrases.append(block, speech: true)
            if phrases.draft(hasRecognizedText: recognized) != nil { drafts.append(tick) }
            if tick == 400 { #expect(final?.count == 64000) }
        }
        #expect(drafts == (recognized ? [32, 90, 148, 206, 264, 322] : [32, 77, 122, 167, 212, 257, 302, 347]))
    }

    @Test func takingTheFinalDoesNotMakeAnOldDraftCurrentAgain() {
        var queue = ClipQueue()
        queue.update([1])
        let draftGeneration = queue.finishedCount
        #expect(queue.next()?.finished == false)
        queue.recognizedDraft(for: draftGeneration)
        #expect(queue.hasRecognizedText)
        queue.finish([1, 2])
        #expect(!queue.hasRecognizedText)
        #expect(queue.next()?.finished == true)
        #expect(!queue.hasFinished)
        #expect(queue.finishedCount != draftGeneration)
        queue.recognizedDraft(for: draftGeneration)
        #expect(!queue.hasRecognizedText)
        let nextGeneration = queue.finishedCount
        queue.update([3])
        #expect(queue.next()?.finished == false)
        #expect(queue.finishedCount == nextGeneration)
    }
}

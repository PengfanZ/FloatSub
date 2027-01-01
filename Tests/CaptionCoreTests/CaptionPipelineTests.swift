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
}

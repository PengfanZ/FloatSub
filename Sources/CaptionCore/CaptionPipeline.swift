/// Start one recognition while presenting the previous line. Await presentation
/// before consuming the result so translations and dialogue stay in order.
public enum CaptionPipeline {
    @MainActor
    public static func run<Line: Sendable>(
        recognize: @escaping @Sendable () async throws -> Line?,
        present: (Line) async throws -> Void
    ) async throws {
        var pending = try await recognize()
        while let line = pending {
            try Task.checkCancellation()
            async let next = recognize()
            try await present(line)
            pending = try await next
        }
    }
}

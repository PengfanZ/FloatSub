/// Keeps the words already on screen while they are about as good as the model's own choice,
/// so an updated translation grows instead of being reworded.
public struct SteadyWording {
    private var shown: ArraySlice<Int32>

    /// The tokens of the translation on screen, or none for a new line.
    public init(_ shown: [Int32]) { self.shown = shown[...] }

    public mutating func pick(best: Int32, score: (Int32) -> Float) -> Int32 {
        guard let kept = shown.popFirst() else { return best }
        // A wider gap keeps more wording, but can change what a corrected line means.
        guard score(best) - score(kept) <= 1.5 else {
            shown = []
            return best
        }
        return kept
    }
}

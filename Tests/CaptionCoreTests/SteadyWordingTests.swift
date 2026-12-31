import Testing
import CaptionCore

struct SteadyWordingTests {
    /// Scores for tokens 1 to 3. Token 1 is always the model's own choice.
    private func pick(_ wording: inout SteadyWording, _ scores: [Float]) -> Int32 {
        wording.pick(best: 1) { scores[Int($0) - 1] }
    }

    @Test func keepsShownWordingThatIsAboutAsGood() {
        var wording = SteadyWording([2, 3])
        #expect(pick(&wording, [10, 9, 0]) == 2)
        #expect(pick(&wording, [10, 0, 9]) == 3)
    }

    @Test func replacesShownWordingThatIsClearlyWorse() {
        var wording = SteadyWording([2])
        #expect(pick(&wording, [10, 7, 0]) == 1)
    }

    @Test func stopsFollowingAfterTheFirstChange() {
        var wording = SteadyWording([2, 3])
        #expect(pick(&wording, [10, 0, 0]) == 1)
        #expect(pick(&wording, [10, 0, 10]) == 1)
    }

    @Test func writesFreelyPastTheShownWording() {
        var wording = SteadyWording([2])
        #expect(pick(&wording, [10, 10, 0]) == 2)
        #expect(pick(&wording, [10, 10, 0]) == 1)
        var empty = SteadyWording([])
        #expect(pick(&empty, [10, 10, 10]) == 1)
    }
}

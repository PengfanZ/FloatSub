import Testing
import CaptionCore

@Test func fixedLanguageRecognition() {
    #expect(!RecognitionMode.fast.effective(source: "ja").needsQwenASR)
    #expect(RecognitionMode.hybrid.effective(source: "zh") == .hybrid)
    #expect(RecognitionMode.hybrid.needsQwenASR)
    #expect(RecognitionMode.qwen.effective(source: "en") == .qwen)
}

@Test func detectionUsesMultilingualRecognizer() {
    for mode in [RecognitionMode.fast, .hybrid, .qwen] {
        #expect(mode.effective(source: nil) == .qwen)
    }
}

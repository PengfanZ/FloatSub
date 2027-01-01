import Testing
import CaptionCore

@Test func everySpokenLanguageHasAPack() {
    for language in CaptionLanguage.spoken {
        #expect(SpeechPack.filename(language.id) != nil)
    }
    #expect(SpeechPack.filename("auto") == nil)
    #expect(SpeechPack.filename("uk") == nil)
}

@Test func relatedLanguagesReuseDownloads() {
    #expect(SpeechPack.filename("es") == SpeechPack.filename("it"))
    #expect(SpeechPack.filename("en") == SpeechPack.filename("ru"))
    #expect(SpeechPack.filename("zh") != SpeechPack.filename("yue"))
}

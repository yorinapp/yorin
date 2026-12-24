import Foundation
import Testing
@testable import TranslationCore

private func ok(_ i: String, _ o: String, _ t: String) -> String? {
    try? SmallModel.validate(input: i, output: o, source: "en", target: t).get()
}

private func bad(_ i: String, _ o: String, _ t: String) -> SmallModel.Reject? {
    if case let .failure(r) = SmallModel.validate(input: i, output: o, source: "en", target: t) {
        return r
    }
    return nil
}

@Suite("Small local models")
struct SmallModelTests {
    @Test func aTranslationPassesAndIsCleaned() {
        #expect(ok("Wait!", "Čekaj!", "sr-Latn") == "Čekaj!")
        #expect(ok("Huh?", "\u{201C}Šta?\u{201D}", "sr-Latn") == "Šta?")
        #expect(ok("Huh?", "Translation: \"Što?\"", "hr") == "Što?")
        #expect(ok("Let's go home.", "Idemo kući.\n\n(Note: informal)", "hr") == "Idemo kući.")
    }

    @Test func namesSoundsAndDotsMayStay() {
        #expect(ok("...", "...", "hr") == "...")
        #expect(ok("Sakura!", "Sakura!", "hr") == "Sakura!")
        #expect(ok("Haaaah!!", "Haaaah!!", "sr-Latn") == "Haaaah!!")
    }

    @Test func copiesAndEnglishAnswersFail() {
        #expect(bad("Where are you going now?", "Where are you going now?", "hr") == .identical)
        #expect(bad("Stop!", "Stop!", "hr") == .identical)
        #expect(bad("Let's go home.", "Let's go to the home now", "hr") == .sourceLanguage)
        #expect(bad("Wait!", "", "hr") == .empty)
        #expect(bad("Wait!", "  \n", "hr") == .empty)
    }

    @Test func cyrillicForALatinTargetFailsButACyrillicTargetWantsIt() {
        #expect(bad("Wait!", "Чекај!", "sr-Latn") == .wrongScript)
        #expect(bad("Wait!", "Čekaј!", "hr") == .wrongScript)
        #expect(ok("Wait!", "Чекај!", "sr") == "Чекај!")
        #expect(ok("Wait for me, Sakura!", "Подожди, Sakura!", "ru") == "Подожди, Sakura!")
        #expect(bad("Wait!", "Wait!", "ru") == .wrongScript)
        #expect(bad("Wait!", "待って", "hr") == .wrongScript)
    }

    @Test func tooLongAndLostPlaceholdersFail() {
        #expect(bad("Yes.", String(repeating: "da ", count: 60), "hr") == .tooLong)
        #expect(bad("Hello \u{27E6}1\u{27E7}!", "Zdravo!", "hr") == .placeholders)
        #expect(ok("Hello \u{27E6}1\u{27E7}!", "Zdravo \u{27E6}1\u{27E7}!", "hr") == "Zdravo \u{27E6}1\u{27E7}!")
    }

    @Test func prompts() {
        #expect(
            SmallModel.lineSystem(source: "en", target: "sr-Latn")
                == "You translate comic dialogue from English to Serbian (Latin script). Reply with the translation only."
        )
        #expect(SmallModel.retrySystem(source: "en", target: "hr")
            .hasSuffix("Write in the Latin alphabet only, never in Cyrillic."))
        #expect(!SmallModel.retrySystem(source: "en", target: "ru").contains("Latin alphabet"))
        let t = SmallModel.turns(attempt: 2, source: "en", target: "hr", input: "Wait!")
        #expect(t.count == 8)
        #expect(t[7] == SmallModel.Turn(.user, "Wait!"))
        #expect(SmallModel.turns(attempt: 1, source: "en", target: "hr", input: "Wait!").count == 2)
        #expect(SmallModel.turns(attempt: 2, source: "en", target: "ru", input: "Wait!").count == 2)
        #expect(SmallModel.maxTokens(for: "Wait!") == 37)
        #expect(SmallModel.needsModel("Huh?"))
        #expect(!SmallModel.needsModel("..."))
        #expect(!SmallModel.needsModel("99"))
    }
}

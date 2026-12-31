import XCTest
@testable import HEX

/// `HeardNameSpelling`: a name you corrected a dictation to, written again when a later
/// dictation hears it as something that is no word.
final class HeardNameSpellingTests: XCTestCase {
    /// English and Spanish, a few everyday words each.
    private let words = LanguageWords(
        has: { ["en", "es"].contains($0) },
        cost: { word, language in
            let english: Set = ["the", "bot", "rock", "cloud", "is", "with", "ask", "so", "call", "then", "about", "it"]
            let spanish: Set = ["el", "con", "io", "hola", "pero"]
            return (language == "en" ? english : language == "es" ? spanish : []).contains(word) ? 8 : nil
        }
    )

    private func spell(
        _ text: String, names: [String] = ["zorvex", "Quibly bot", "Quibly", "plombusio"], known: [String] = [],
        languages: [String] = ["en", "es"]
    ) -> String {
        HeardNameSpelling.apply(names, known: known, to: text, languages: languages, words: words)
    }

    func testSpellingsASpeechServiceSwapsSoundTheSame() {
        XCTAssertEqual(HeardNameSpelling.sounds("zorvex"), "sorbeks")
        XCTAssertEqual(HeardNameSpelling.sounds("sorbecks"), "sorbeks")
        XCTAssertEqual(HeardNameSpelling.sounds("quiblybot"), "kiblibot")
        XCTAssertEqual(HeardNameSpelling.sounds("kibblybot"), "kiblibot")
        XCTAssertEqual(HeardNameSpelling.sounds("yanko"), HeardNameSpelling.sounds("janko"), "y before a vowel hushes as j does")
        XCTAssertEqual(HeardNameSpelling.sounds("schanko"), HeardNameSpelling.sounds("shanko"))
        XCTAssertEqual(HeardNameSpelling.sounds("chanko"), HeardNameSpelling.sounds("janko"))
        XCTAssertEqual(HeardNameSpelling.sounds("phil"), "fil")
        XCTAssertEqual(HeardNameSpelling.sounds("cecil"), "sesil")
        XCTAssertEqual(HeardNameSpelling.sounds("hello"), "elo")
    }

    func testAHeardNonWordThatSoundsLikeANameIsWrittenAsTheName() {
        XCTAssertEqual(spell("ask sorbex about it"), "ask zorvex about it", "the same sounds")
        XCTAssertEqual(spell("ask zorbecks about it"), "ask zorvex about it")
        XCTAssertEqual(spell("ask sorvek about it"), "ask zorvex about it", "one sound off a long name")
        XCTAssertEqual(spell("ask sorfek about it"), "ask zorvex about it", "two off one of seven sounds")
        XCTAssertEqual(spell("ask sarfek about it"), "ask sarfek about it", "three is another word")
        XCTAssertEqual(spell("hola con jorbex"), "hola con zorvex", "in any language")
        XCTAssertEqual(spell("call kibblybot then"), "call Quibly bot then", "one heard word for a name of two")
        XCTAssertEqual(spell("call kwibly then"), "call Quibly then", "one off a name of five sounds")
        XCTAssertEqual(spell("call kwibla then"), "call kwibla then", "two is too many for it")

        // Kept as you wrote it; a name in lower case takes the capital of what was heard.
        XCTAssertEqual(spell("Sorbex is with Kibblybot."), "Zorvex is with Quibly bot.")
        XCTAssertEqual(spell("Ask Sorbex's bot, then"), "Ask Zorvex's bot, then")

        // Short names only as they sound.
        XCTAssertEqual(spell("ask sor", names: ["zor"]), "ask zor")
        XCTAssertEqual(spell("ask sora", names: ["zor"]), "ask sora")
        XCTAssertEqual(spell("ask so", names: ["zo"]), "ask so")
    }

    func testTwoHeardWordsThatSpellANameAreWrittenAsIt() {
        XCTAssertEqual(spell("ask plombus io about it"), "ask plombusio about it", "one of them an everyday word")
        XCTAssertEqual(spell("ask Plombus.io about it"), "ask Plombusio about it")
        XCTAssertEqual(spell("ask plombus-io about it"), "ask plombusio about it")
        XCTAssertEqual(spell("ask plom busio"), "ask plombusio", "neither is a word")
        XCTAssertEqual(spell("ask plom, busio"), "ask plom, busio", "a comma parts them")
        XCTAssertEqual(spell("ask plomvus io about it"), "ask plombusio about it", "b and v sound the same")
        XCTAssertEqual(spell("ask plombas io about it"), "ask plombas io about it", "an everyday word among them: exactly, or not at all")
        XCTAssertEqual(spell("ask sor bex about it"), "ask zorvex about it", "neither is a word")
        XCTAssertEqual(spell("ask sor fek about it"), "ask zorvex about it", "then they may be as far off as one word")
    }

    func testAnEverydayWordOrOneOfYoursIsNeverRewritten() {
        XCTAssertEqual(spell("the cloud is so big", names: ["Klowd"]), "the cloud is so big")
        XCTAssertEqual(spell("the clowd is so big", names: ["Klowd"]), "the Klowd is so big")
        XCTAssertEqual(spell("ask rock bot", names: ["Drock bot"]), "ask rock bot", "two everyday words that are not its spelling")
        XCTAssertEqual(spell("ask rockbot", names: ["Drock bot"]), "ask Drock bot")
        XCTAssertEqual(spell("ask Zorvex and zorvex"), "ask Zorvex and zorvex", "heard right")
        XCTAssertEqual(spell("call Quibly Bot then"), "call Quibly Bot then")
        XCTAssertEqual(spell("ask sorbek", known: ["Sorbek"]), "ask sorbek", "a word the keys learned")
        XCTAssertEqual(spell("ask sorbek", names: ["zorvex", "sorbek"]), "ask sorbek", "another name of yours")
        XCTAssertEqual(spell("ask sorbex7 and sorbex 7"), "ask sorbex7 and zorvex 7", "nothing with a digit in it")
        XCTAssertEqual(spell("ask sorbex", names: ["zorvex", "sorbecs"]), "ask sorbex", "two names as near: as heard")
        XCTAssertEqual(spell("ask sorbex", names: []), "ask sorbex")
        XCTAssertEqual(spell("", names: ["zorvex"]), "")
        XCTAssertEqual(spell("ask сорбекс", names: ["zorvex"]), "ask сорбекс", "other scripts are left alone")
    }

    /// A language with no word list can't say what is no word: only two words that spell a
    /// name exactly are rewritten then.
    func testWithoutAWordListForEveryLanguageOnlyExactSpellingsCount() {
        XCTAssertEqual(spell("ask sorbex about it", languages: ["en", "ko"]), "ask sorbex about it")
        XCTAssertEqual(spell("ask plombus io about it", languages: ["en", "ko"]), "ask plombusio about it")
        XCTAssertEqual(spell("ask sorbex about it", languages: []), "ask sorbex about it")
    }

    /// The whole of it: the dictation pipeline writes the name after vocabulary's spellings.
    func testADictationWritesTheNameItHeardAsNoWord() async {
        var pipeline = DictationPipeline(style: .verbatim, language: "en-US", names: ["Zorvex"])
        pipeline.nameLanguages = ["en"]
        let stages = await pipeline.run("I had lunch with Sorbecks and the cloud.")
        XCTAssertEqual(stages.spelled, "I had lunch with Zorvex and the cloud.")
        XCTAssertEqual(stages.formatted, "I had lunch with Zorvex and the cloud.")

        pipeline.keyboardWords = ["sorbecks"]
        let kept = await pipeline.run("I had lunch with Sorbecks and the cloud.")
        XCTAssertEqual(kept.spelled, "I had lunch with Sorbecks and the cloud.", "a word the keys learned is right as it is")
    }
}

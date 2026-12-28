import UIKit
import XCTest
@testable import HEX

/// Words autocorrect changed against the typist, and keys that did something else than they
/// said, in Record typing logs of English keys with Español beside them: each as its smallest
/// case.
@MainActor
final class KeepsWhatYouTypedTests: XCTestCase {
    /// `UITextChecker` with the guesses the logs showed, whatever the iOS version says today.
    private final class GuessingChecker: TextChecking {
        var valid: Set<String> = []
        var guessTable: [String: [String]] = [:]
        func isWordValid(_ word: String) -> Bool { valid.contains(word.lowercased()) }
        func guesses(for word: String) -> [String] { guessTable[word.lowercased()] ?? [] }
        func completions(for prefix: String) -> [String] { [] }
    }

    private var suiteName: String!
    private var defaults: UserDefaults!
    private var target: FixtureTextTarget!
    private var engine: FullKeyboardEngine!
    private var english: GuessingChecker!
    private var now: TimeInterval = 300

    override func setUp() async throws {
        suiteName = "KeepsWhatYouTypedTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        english = GuessingChecker()
        english.valid = [
            "the", "that", "fox", "is", "it", "ok", "cat", "brown", "jump", "jumped", "teens", "grazier", "going", "don't", "that's",
        ]
        english.guessTable = [
            "aprox": ["aproe", "approx"], "tenes": ["teens", "tense"], "grazie": ["grazier", "graze"],
            "goim": ["goin", "going"], "tenés": ["teens"], "rima's": ["rim's"], "teh": ["the"],
        ]
        let spanish = GuessingChecker()
        spanish.valid = ["es", "que", "si", "tenés", "tienes"]
        spanish.guessTable = ["grazie": ["gracia"], "tenes": ["tenis"]]
        target = FixtureTextTarget()
        target.autocapitalizationType = UITextAutocapitalizationType.none
        let autocorrect = AutocorrectEngine(checker: english, learnedWords: LearnedWordsStore(defaults: defaults))
        engine = FullKeyboardEngine(suggestionExecution: .immediate, target: target, autocorrect: autocorrect)
        engine.width = 402
        engine.clock = { [unowned self] in self.now }
        engine.language = .english
        autocorrect.setPartner(.spanish, available: ["en_US", "es_MX"], checker: spanish)
        engine.configureForField()
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suiteName) }

    private func useTypingModels() throws {
        let model = try XCTUnwrap(TypingDecoderModel.bundled("en"))
        engine.autocorrect.decoder = TypingDecoder(model: model)
        engine.autocorrect.partner?.decoder = TypingDecoder(model: try XCTUnwrap(TypingDecoderModel.bundled("es-vos")))
        engine.letterOdds = model
        engine.configureForField()
    }

    /// `text` in the field with the cursor `back` characters from its end, as the host says.
    private func field(_ text: String, back: Int = 0) {
        while target.hasText {
            target.adjustTextPosition(byCharacterOffset: 1000)
            target.deleteBackward()
        }
        target.insertText(text)
        target.adjustTextPosition(byCharacterOffset: -back)
        engine.configureForField()
    }

    private func press(_ point: CGPoint, wait: TimeInterval = 0.4) {
        engine.touchBegan(id: 1, at: point)
        engine.touchEnded(id: 1, at: point)
        now += wait
    }

    private func tap(_ kind: KeyKind) {
        let key = engine.layout.key(kind)!.frame
        press(CGPoint(x: key.midX, y: key.midY))
    }

    private func type(_ text: String) {
        for ch in text { tap(ch == " " ? .space : .character(String(ch))) }
    }

    private func mark(_ mark: String) {
        tap(.layerSwitch(.numbers))
        tap(.character(mark))
        if engine.layout.layer != .letters { tap(.layerSwitch(.letters)) }
    }

    private func typed(_ text: String, after before: String = "") -> String {
        field(before)
        type(text)
        return String(target.text.dropFirst(before.count))
    }

    /// What space makes of `word`, typed with the keys but with a letter that has no tap.
    private func fixWithoutTaps(_ word: String) -> String? {
        engine.autocorrect.decoderTaps = nil
        engine.autocorrect.untouchedWord = nil
        return engine.autocorrect.replacementOnSpace(beforeInput: word, field: .text, autocorrectionType: .default)?.replacement
    }

    // MARK: The phone's guesses

    /// With the typing models the phone's dictionary says what is a word and no longer what one
    /// should have been: "aprox" went in as "aproe", "tenes" as "teens", "grazie" as "grazier".
    func testThePhonesGuessesStayOutOfEnglishAndSpanish() throws {
        try useTypingModels()
        XCTAssertEqual(typed("aprox "), "aprox ")
        XCTAssertNotEqual(typed("tenes "), "teens ")
        XCTAssertNotEqual(typed("grazie "), "grazier ")
        XCTAssertNotEqual(typed("goim "), "goin ")

        // Without the word's taps nobody reads it: it stays as typed.
        for word in ["aprox", "tenes", "grazie", "goim", "rima's"] { XCTAssertNil(fixWithoutTaps(word), word) }
        // Slips the keys can read are still fixed.
        XCTAssertEqual(typed("teh "), "the ")
        XCTAssertEqual(typed("thst "), "that ")
    }

    /// Without a typing model the dictionary is all there is.
    func testTheDictionaryStillGuessesWithoutATypingModel() {
        XCTAssertEqual(engine.autocorrect.dictionaryFix(for: "goim"), "goin")
        XCTAssertEqual(typed("goim "), "goin ")
        XCTAssertFalse(engine.autocorrect.leavesGuessesToModel)
    }

    /// The typing models read no apostrophe, so a slip in a contraction typed with its own is
    /// matched to Hex's list of them.
    func testAContractionTypedWithItsApostropheIsStillFixed() throws {
        try useTypingModels()
        XCTAssertEqual(fixWithoutTaps("dom't"), "don't")
        XCTAssertEqual(fixWithoutTaps("Dom't"), "Don't")
        XCTAssertEqual(fixWithoutTaps("didm't"), "didn't")
        XCTAssertEqual(fixWithoutTaps("thst's"), "that's")
        for word in ["don't", "that's", "ig's", "sue's", "rima's", "sami's", "santi's", "o'brien"] { XCTAssertNil(fixWithoutTaps(word), word) }
    }

    /// iOS's own dictionaries take "dom't" and "cam't" for words, in English and in Spanish, as
    /// they do "dom" and "cam": a stand-in that knows neither hid that they stayed as typed.
    func testNegativeContractionsAreFixedWhateverTheRealDictionariesSay() throws {
        let alone = try realCorrector(.english, beside: nil), both = try realCorrector(.english, beside: .spanish)
        let spanishFirst = try realCorrector(.spanish, beside: .english)
        for corrector in [alone, both, spanishFirst] {
            for (typed, meant) in [("dom't", "don't"), ("Dom't", "Don't"), ("didm't", "didn't"), ("cam't", "can't"), ("wom't", "won't"), ("ism't", "isn't")] {
                XCTAssertEqual(fix(typed, corrector), meant, typed)
            }
            // Two contractions as near, other real endings, capitals, and words of their own.
            for word in ["son't", "don't", "can't", "ain't", "shan't", "mightn't", "daren't", "that'd", "why'd", "how'd", "three's", "herd's", "DOM'T"] {
                XCTAssertNil(fix(word, corrector), word)
            }
        }
        alone.loadLexiconEntries([("dom't", "dom't")])
        XCTAssertNil(fix("dom't", alone), "your own word")
        both.suppressAndKeep("dom't")
        XCTAssertNil(fix("dom't", both), "taken back once")
    }

    /// A name the typing model does not read, for its apostrophe or for an accent picked from its
    /// key's menu, takes the capital the same name gets when it does.
    func testANameTheTypingModelCannotReadTakesItsCapital() throws {
        let both = try realCorrector(.english, beside: .spanish), spanish = try realCorrector(.spanish, beside: nil)
        for (typed, meant) in [("mary's", "Mary's"), ("monday's", "Monday's"), ("london's", "London's"), ("sofia's", "Sofia's")] {
            XCTAssertEqual(fix(typed, both), meant, typed)
        }
        for (typed, meant) in [("méxico", "México"), ("josé", "José"), ("sofía", "Sofía")] { XCTAssertEqual(fix(typed, spanish), meant, typed) }
        // Words too, names already right, and no name at all.
        for word in ["john's", "will's", "dog's", "today's", "ig's", "Mary's", "rima's"] { XCTAssertNil(fix(word, both), word) }
        for word in ["así", "aprox", "tenes"] { XCTAssertNil(fix(word, spanish), word) }
        both.addsCapitals = false
        XCTAssertNil(fix("mary's", both), "Auto-capitalization off")
    }

    /// Autocorrect with iOS's own dictionaries and the bundled typing models.
    private func realCorrector(_ language: KeyboardLanguage, beside partner: KeyboardLanguage?) throws -> AutocorrectEngine {
        let keys = try XCTUnwrap(TypingDecoder.Keys(layout: KeyboardLayout(width: 402)))
        func model(_ language: KeyboardLanguage) throws -> TypingDecoder {
            TypingDecoder(model: try XCTUnwrap(TypingDecoderModel.bundled(language.rawValue)))
        }
        let corrector = AutocorrectEngine(checker: SystemTextChecker(), learnedWords: LearnedWordsStore(defaults: nil))
        corrector.setLanguage(language)
        corrector.decoder = try model(language)
        corrector.decoderKeys = keys
        if let partner {
            corrector.setPartner(partner)
            corrector.partner?.decoder = try model(partner)
            corrector.partner?.decoderKeys = keys
        }
        return corrector
    }

    private func fix(_ word: String, _ corrector: AutocorrectEngine) -> String? {
        corrector.decoderTaps = nil
        return corrector.replacementOnSpace(beforeInput: "x " + word, field: .text, autocorrectionType: .default)?.replacement
    }

    // MARK: Words you didn't type

    /// Going back to a word and pressing space or a mark after it leaves it as it reads.
    func testAWordTheKeysDidNotTypeIsNeverCorrected() throws {
        for models in [false, true] {
            if models { try useTypingModels() }
            for word in ["aprox", "teh", "tenes", "goim", "dont"] {
                field("es \(word) ok", back: 3)
                XCTAssertFalse(engine.suggestions.contains(where: \.willAutoReplace), "\(word): the strip says so too")
                tap(.space)
                XCTAssertTrue(target.text.hasPrefix("es \(word) "), target.text)
                field("es \(word)")
                mark(",")
                XCTAssertEqual(target.text, "es \(word),")
                field("es \(word)")
                tap(.returnKey)
                XCTAssertEqual(target.text, "es \(word)\n")
            }
            XCTAssertEqual(typed("teh "), "the ", "one you typed still is")
        }
    }

    /// One letter typed at its end makes it yours to have corrected, and a text replacement
    /// is what you asked for however the word got there.
    func testAnUntouchedWordStillTakesATextReplacementAndYourOwnTyping() {
        engine.autocorrect.loadLexiconEntries([("omw", "On my way!")])
        field("omw")
        tap(.space)
        XCTAssertEqual(target.text, "On my way! ")
        field("te")
        type("h ")
        XCTAssertEqual(target.text, "the ")
    }

    // MARK: Taking a correction back

    /// "aprox" became "aproe": the wrong letter erased and typed again is a no, as erasing and
    /// typing the whole word already was.
    func testErasingTheEndOfACorrectionAndTypingItAgainKeepsYourWord() {
        english.guessTable["aprox"] = ["aproe"]
        XCTAssertEqual(typed("aprox ", after: "es "), "aproe ")
        tap(.delete)
        tap(.delete)
        XCTAssertEqual(target.text, "es apro")
        type("x")
        XCTAssertFalse(engine.suggestions.contains(where: \.willAutoReplace))
        type(" ")
        XCTAssertEqual(target.text, "es aprox ")
        type("aprox ")
        XCTAssertEqual(target.text, "es aprox aprox ", "nor again later")
    }

    /// The same in a host that reports each edit back at once, erased letter by letter past
    /// where it was first wrong.
    func testErasingACorrectionInStepsIsStillANoWhereTheHostReportsEveryEdit() {
        target.onTextDidChange = { [unowned self] in engine.textDidChange() }
        defer { target.onTextDidChange = nil }
        XCTAssertEqual(typed("teh "), "the ")
        for _ in 0..<4 { tap(.delete) }
        XCTAssertEqual(target.text, "")
        type("teh ")
        XCTAssertEqual(target.text, "teh ")
    }

    /// Only the space taken back, or another word typed from what is left, is no such thing.
    func testDeletingTheSpaceOrTypingAnotherWordIsNoRefusal() {
        XCTAssertEqual(typed("teh "), "the ")
        tap(.delete)
        XCTAssertFalse(engine.autocorrect.isDismantledRetype(beforeInput: target.text))
        tap(.delete)
        type("at ")
        XCTAssertEqual(target.text, "that ")
        type("teh ")
        XCTAssertEqual(target.text, "that the ")
    }

    // MARK: A space before a mark

    /// Before a closing mark the space bar types a space: one held back looked like a dead key,
    /// and delete then seemed not to delete.
    func testTheSpaceBarTypesASpaceBeforeAClosingMark() {
        field("the brown fox.", back: 1)
        tap(.space)
        XCTAssertEqual(target.text, "the brown fox .")
        type("ok")
        XCTAssertEqual(target.text, "the brown fox ok.")
        tap(.delete)
        XCTAssertEqual(target.text, "the brown fox o.")

        field("fox.", back: 1)
        tap(.space)
        tap(.delete)
        XCTAssertEqual(target.text, "fox.", "delete takes the space it shows")
        tap(.delete)
        XCTAssertEqual(target.text, "fo.")
        field("fox)", back: 1)
        press(CGPoint(x: engine.layout.key(.space)!.frame.midX, y: engine.layout.key(.space)!.frame.midY), wait: 0.1)
        tap(.space)
        XCTAssertEqual(target.text, "fox  )", "no period typed for two spaces against a mark")
    }

    /// A pick there still goes against the mark, and the space bar then types the space it
    /// held back; delete takes a letter.
    func testAPickBeforeAClosingMarkTakesASpaceOrADeleteThatShows() throws {
        func pick() throws {
            field("the jump.", back: 1)
            engine.acceptSuggestion(KeyboardSuggestion(displayText: "jumped", replacement: "jumped", kind: .secondary))
            now += 0.15
            XCTAssertEqual(target.text, "the jumped.", "no space before a closing mark")
        }
        try pick()
        tap(.space)
        XCTAssertEqual(target.text, "the jumped .")
        type("ok")
        XCTAssertEqual(target.text, "the jumped ok.")
        try pick()
        type("ok")
        XCTAssertEqual(target.text, "the jumped ok.", "the next word brings its space")
        try pick()
        tap(.delete)
        XCTAssertEqual(target.text, "the jumpe.")
    }

    // MARK: Delete above return

    /// The gap between delete and the return key under it is delete's: a thumb there missed
    /// delete, and a line typed instead is erased at once.
    func testTheGapBetweenDeleteAndReturnIsDeletes() throws {
        for width in [375.0, 393, 402, 440] {
            engine.width = width
            let delete = try XCTUnwrap(engine.layout.key(.delete)), enter = try XCTUnwrap(engine.layout.key(.returnKey))
            for y in [delete.frame.maxY + 1, enter.hitFrame.minY + 0.5, enter.frame.minY - 0.5] {
                field("hola")
                let gap = CGPoint(x: delete.frame.midX, y: y)
                XCTAssertEqual(engine.keyKind(at: gap), .delete, "the tick is delete's")
                press(gap)
                XCTAssertEqual(target.text, "hol", "\(width): \(y)")
            }
            field("hola")
            press(CGPoint(x: delete.frame.midX, y: enter.frame.minY + 1))
            XCTAssertEqual(target.text, "hola\n", "return's own top edge")
            now += 1
            // Left of delete the gap is still return's.
            if enter.hitFrame.minX < delete.hitFrame.minX - 4 {
                field("hola")
                press(CGPoint(x: delete.hitFrame.minX - 2, y: enter.frame.minY - 0.5))
                XCTAssertEqual(target.text, "hola\n")
                now += 1
            }
        }
    }

    /// Two quick returns are two returns, though the second lands a little high.
    func testAQuickSecondReturnInTheGapIsAReturn() throws {
        let enter = try XCTUnwrap(engine.layout.key(.returnKey)), delete = try XCTUnwrap(engine.layout.key(.delete))
        let gap = CGPoint(x: delete.frame.midX, y: enter.frame.minY - 2)
        field("hola")
        press(CGPoint(x: delete.frame.midX, y: enter.frame.midY), wait: 0.15)
        press(gap, wait: 0.15)
        XCTAssertEqual(target.text, "hola\n\n")
        press(gap)
        XCTAssertEqual(target.text, "hola\n\n\n", "and a third")
        now += 1
        press(gap)
        XCTAssertEqual(target.text, "hola\n\n", "a second later it is delete again")
    }

    // MARK: Abbreviations

    func testAPeriodAfterASpanishAbbreviationLeavesItAlone() {
        for word in ["aprox", "depto", "avda"] {
            english.guessTable[word] = ["aproe"]
            field("")
            type(word)
            mark(".")
            XCTAssertEqual(target.text, word + ".")
        }
        XCTAssertTrue(engine.autocorrect.isAbbreviation("Aprox"))
        XCTAssertTrue(engine.autocorrect.isAbbreviation("approx"))
        engine.autocorrect.setPartner(nil)
        XCTAssertFalse(engine.autocorrect.isAbbreviation("aprox"), "only with Spanish among the keyboard's languages")
    }
}

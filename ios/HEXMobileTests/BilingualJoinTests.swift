import UIKit
import XCTest
@testable import HEX

/// Two typed words joined into one (`AutocorrectEngine.merge`) beside a second language.
@MainActor
final class BilingualJoinTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var target: FixtureTextTarget!
    private var engine: FullKeyboardEngine!
    private var now: TimeInterval = 100

    override func setUp() async throws {
        suiteName = "BilingualJoinTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    /// An English keyboard with Spatial autocorrect, and Spanish beside it when `spanish`.
    private func useKeyboard(spanish: Bool) throws {
        target = FixtureTextTarget()
        target.autocapitalizationType = UITextAutocapitalizationType.none
        let autocorrect = AutocorrectEngine(checker: SystemTextChecker(), learnedWords: LearnedWordsStore(defaults: defaults))
        engine = FullKeyboardEngine(suggestionExecution: .immediate, target: target, autocorrect: autocorrect)
        engine.width = 393
        engine.clock = { [unowned self] in self.now }
        engine.configureForField()
        let english = try XCTUnwrap(TypingDecoderModel.bundled("en"))
        autocorrect.decoder = TypingDecoder(model: english)
        engine.letterOdds = english
        guard spanish else { return }
        let words = SpanishWords()
        autocorrect.setPartner(.spanish, available: ["en_US", "es_ES"], checker: words)
        autocorrect.partner?.decoder = TypingDecoder(model: try XCTUnwrap(TypingDecoderModel.bundled("es")))
    }

    private func tap(at point: CGPoint) {
        engine.touchBegan(id: 1, at: point)
        engine.touchEnded(id: 1, at: point)
        now += 0.2
    }

    private func type(_ text: String) {
        for character in text {
            let key = engine.layout.key(character == " " ? .space : .character(String(character)))!.frame
            tap(at: CGPoint(x: key.midX, y: key.midY))
        }
    }

    /// A space at the space bar's top edge, under `letter`: where a tap meant for that letter
    /// lands low, and where this log's space taps land high.
    private func edgeSpace(under letter: Character) {
        let key = engine.layout.key(.character(String(letter)))!.frame
        let point = CGPoint(x: key.midX, y: engine.layout.key(.space)!.hitFrame.minY + 1)
        XCTAssertEqual(engine.layout.hitTest(point)?.kind, .space)
        tap(at: point)
    }

    /// Record typing logs, 2026-12-29: "con que", the first words of a message, became
    /// "connie". English knew no "que", so the pair cost it more than the name did.
    func testTwoWordsOfTheOtherLanguageStayTwoWords() throws {
        try useKeyboard(spanish: false)
        type("con")
        edgeSpace(under: "n")
        type("que ")
        XCTAssertFalse(target.text.hasPrefix("con que"), "English alone joins them: \(target.text)")

        try useKeyboard(spanish: true)
        type("con")
        edgeSpace(under: "n")
        type("que ")
        XCTAssertEqual(target.text, "con que ")
    }

    /// 2026-12-28: "un pxo" (for "un poco") after "podemos hablar" became "unbox". After words
    /// in the other language, a word of its own is never joined to the next.
    func testAWordOfTheOtherLanguageIsNotJoinedAfterWordsInIt() throws {
        try useKeyboard(spanish: true)
        type("podemos hablar un")
        edgeSpace(under: "b")
        type("pxo ")
        XCTAssertTrue(target.text.hasPrefix("podemos hablar un "), target.text)
    }

    /// The keyboard's own language still joins its words beside a second one.
    func testTheKeyboardsLanguageStillJoinsItsWords() throws {
        try useKeyboard(spanish: true)
        type("the deli")
        edgeSpace(under: "c")
        type("ate ")
        XCTAssertEqual(target.text, "the delicate ")

        try useKeyboard(spanish: true)
        type("deli")
        edgeSpace(under: "c")
        type("ate ")
        XCTAssertEqual(target.text, "delicate ", "and with nothing before to tell the language")
    }
}

/// The Spanish dictionary as far as these tests go.
@MainActor
private final class SpanishWords: TextChecking {
    private let valid: Set<String> = ["con", "que", "un", "podemos", "hablar", "poco", "ate"]
    func isWordValid(_ word: String) -> Bool { valid.contains(word.lowercased()) }
    func guesses(for word: String) -> [String] { [] }
    func completions(for prefix: String) -> [String] { [] }
}

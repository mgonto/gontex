import UIKit
import XCTest
@testable import HEX

/// English keys with Español beside them (bilingual autocorrect, Swipe in all languages) on a
/// Duo's cover screen: slips Record typing logs showed there, each as its smallest case.
@MainActor
final class SpanishBesideEnglishTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var target: FixtureTextTarget!
    private var engine: FullKeyboardEngine!
    private var plane: KeyboardKeyPlaneView!
    private var now: TimeInterval = 200

    override func setUp() async throws {
        suiteName = "SpanishBesideEnglishTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        target = FixtureTextTarget()
        target.autocapitalizationType = UITextAutocapitalizationType.none
        let english = try XCTUnwrap(TypingDecoderModel.bundled("en")), spanish = try XCTUnwrap(TypingDecoderModel.bundled("es-vos"))
        let autocorrect = AutocorrectEngine(checker: SystemTextChecker(), learnedWords: LearnedWordsStore(defaults: defaults))
        engine = FullKeyboardEngine(suggestionExecution: .immediate, target: target, autocorrect: autocorrect)
        engine.posture = .cover
        engine.width = 452
        engine.clock = { [unowned self] in self.now }
        engine.language = .english
        autocorrect.setPartner(.spanish)
        autocorrect.decoder = TypingDecoder(model: english)
        autocorrect.partner?.decoder = TypingDecoder(model: spanish)
        engine.letterOdds = english
        engine.configureForField()
        plane = KeyboardKeyPlaneView(engine: engine)
        plane.swipe = SwipeTyping(engine: engine, model: english, others: [spanish])
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suiteName) }

    private func clear(_ text: String = "") {
        while target.hasText { target.deleteBackward() }
        if !text.isEmpty { target.insertText(text) }
        engine.configureForField()
    }

    private func press(_ point: CGPoint) {
        engine.touchBegan(id: 1, at: point)
        engine.touchEnded(id: 1, at: point)
        now += 0.3
    }

    /// `off`: how far right of its key's middle a letter's tap lands, in keys, by its place.
    private func type(_ text: String, off: [Int: CGFloat] = [:]) throws {
        for (i, ch) in text.enumerated() {
            let key = try XCTUnwrap(engine.layout.key(ch == " " ? .space : .character(String(ch)))).frame
            press(CGPoint(x: key.midX + (off[i] ?? 0) * key.width, y: key.midY))
        }
    }

    private func typed(_ text: String, off: [Int: CGFloat] = [:], after before: String = "") throws -> String {
        clear(before)
        try type(text, off: off)
        return String(target.text.dropFirst(before.count))
    }

    private func swipe(_ points: [CGPoint]) {
        func sample(_ p: CGPoint) -> TypingLogTouchSample { TypingLogTouchSample(point: p, timestamp: now) }
        plane.began(id: 5, sample: sample(points[0]))
        for p in points.dropFirst() { plane.moved(id: 5, sample: sample(p)) }
        plane.ended(id: 5, sample: sample(points[points.count - 1]))
        now += 0.5
    }

    private func swipe(_ word: String) { swipe(SwipePath.through(word, keys: engine.swipeKeys)) }

    // MARK: Corrections

    func testShortPartnerWordsSurviveAnEmptyFieldAndASentenceBreak() throws {
        XCTAssertEqual(try typed("ni idea "), "ni idea ")
        XCTAssertEqual(try typed("ni ", off: [0: 0.25, 1: 0.1], after: "I know. "), "ni ")
        XCTAssertEqual(try typed("ni ", after: "I live "), "in ", "English context still fixes a transposition")
        XCTAssertEqual(try typed("in "), "in ")
    }

    func testStripPrefersTheAccentedWordOverALongerCompletion() throws {
        clear("voy para ")
        try type("ahi")
        XCTAssertEqual(engine.suggestions.dropFirst().first?.replacement, "ahí")
        XCTAssertEqual(engine.suggestions.first?.replacement, "ahi")
        try type(" ")
        XCTAssertEqual(target.text, "voy para ahi ")
        engine.autocorrect.setVocabulary(["ahijado"])
        clear("voy para ")
        try type("ahi")
        XCTAssertEqual(engine.suggestions.dropFirst().first?.replacement, "ahijado")
        engine.autocorrect.setVocabulary([])
        clear("voy para ")
        engine.autocorrect.isEnabled = false
        try type("ahi")
        XCTAssertFalse(engine.suggestions.contains(where: \.willAutoReplace))
    }

    func testTheLanguageBeforeABorderTapHelpsStartTheNextWord() throws {
        engine.posture = .unfoldedTall
        engine.width = 655
        let w = try XCTUnwrap(engine.layout.key(.character("w")))
        let edge = CGPoint(x: w.hitFrame.minX + 1, y: w.frame.midY)
        clear("tengo ganas de decirte ")
        press(edge)
        XCTAssertTrue(target.text.hasSuffix(" q"))
        try type("ue ")
        XCTAssertTrue(target.text.hasSuffix(" que "))
        clear("no se ")
        press(edge)
        try type("ue ")
        XCTAssertTrue(target.text.hasSuffix(" que "))
        clear()
        press(edge)
        try type("ue ")
        XCTAssertTrue(target.text.hasSuffix("que "))
        clear("we know that ")
        press(edge)
        try type("e ")
        XCTAssertTrue(target.text.hasSuffix(" we "))
        clear("tengo ganas de decirte ")
        XCTAssertEqual(engine.key(at: CGPoint(x: w.frame.midX, y: w.frame.midY))?.character, "w")
        target.autocorrectionType = .no
        XCTAssertEqual(engine.key(at: edge)?.character, "w")
    }

    /// Where nothing before says which language, the likelier reading of the taps goes in, not
    /// English's whenever neither fix is one letter away.
    func testTheLikelierFixOfTheTwoLanguagesGoesIn() throws {
        XCTAssertEqual(try typed("fuia ", off: [0: -0.3]), "fui a ")
        XCTAssertEqual(try typed("frlo ", off: [1: -0.4, 3: -0.4]), "feliz ")
        XCTAssertEqual(try typed("eb ", off: [1: 0.4]), "en ")
        XCTAssertEqual(try typed("alsp "), "also ")
        XCTAssertEqual(try typed("chexk "), "check ")
        XCTAssertEqual(try typed("eb ", after: "I want to "), "be ")
        XCTAssertEqual(try typed("minita "), "minita ")
    }

    func testAWordDrawnOutIsLeftAlone() throws {
        for word in ["siii", "nooo", "holaaa", "sooo", "yesss"] { XCTAssertEqual(try typed(word + " "), word + " ") }
        XCTAssertEqual(try typed("helko ", off: [3: 0.4]), "hello ", "a slip is still one")
    }

    /// The first letters of a swiped word have no taps; typing on from it used to leave the
    /// whole word to the dictionary, which made "teens" of "tenes".
    func testASwipedWordFinishedByHandIsReadByItsTaps() throws {
        clear()
        swipe("tener")
        XCTAssertEqual(target.text, "tener")
        engine.deletesSwipedWordsLetterByLetter = true
        engine.deleteBackward()
        XCTAssertEqual(target.text, "tene")
        try type("s ")
        XCTAssertEqual(target.text, "tenés ")
    }

    // MARK: Letters

    /// On the border of two letters the likelier next one wins, in either language: English's
    /// words alone made "mako" of "malo".
    func testNextLetterOddsCountBothLanguages() throws {
        let l = try XCTUnwrap(engine.layout.key(.character("l"))), k = try XCTUnwrap(engine.layout.key(.character("k")))
        let border = CGPoint(x: l.hitFrame.minX + 1, y: l.frame.midY)
        clear()
        try type("ma")
        XCTAssertEqual(engine.key(at: border)?.character, "l")
        engine.autocorrect.partner?.decoder = nil
        XCTAssertEqual(engine.key(at: border)?.character, "k", "English alone: make, makes")
        engine.autocorrect.partner?.decoder = TypingDecoder(model: try XCTUnwrap(TypingDecoderModel.bundled("es-vos")))
        // What only one language has begun is that one's to say.
        clear()
        try type("chec")
        XCTAssertEqual(engine.key(at: CGPoint(x: k.hitFrame.minX - 1, y: k.frame.midY))?.character, "k")
        for word in ["malo ", "onda ", "the ", "what ", "que ", "jajaja "] { XCTAssertEqual(try typed(word), word) }
    }

    // MARK: Delete

    /// A thumb aimed at delete on the cover comes down on l's bottom edge.
    func testATapJustAboveDeleteDeletesOnTheCover() throws {
        let delete = try XCTUnwrap(engine.layout.key(.delete)), l = try XCTUnwrap(engine.layout.key(.character("l")))
        let above = CGPoint(x: min(delete.frame.midX, l.hitFrame.maxX - 2), y: delete.hitFrame.minY - 6)
        XCTAssertEqual(engine.layout.hitTest(above)?.character, "l")
        clear("hol")
        press(above)
        XCTAssertEqual(target.text, "ho")
        // Before the next key goes down, as fast typing has it.
        engine.touchBegan(id: 1, at: above)
        engine.touchBegan(id: 2, at: CGPoint(x: l.frame.midX, y: l.frame.midY))
        engine.touchEnded(id: 1, at: above)
        engine.touchEnded(id: 2, at: CGPoint(x: l.frame.midX, y: l.frame.midY))
        XCTAssertEqual(target.text, "hl")

        // Higher on l, with nothing to delete, or on any other screen it is an l.
        clear("ho")
        press(CGPoint(x: above.x, y: delete.hitFrame.minY - FullKeyboardEngine.deleteReachUp - 1))
        XCTAssertEqual(target.text, "hol")
        clear()
        press(above)
        XCTAssertEqual(target.text, "l")
        engine.posture = .phone
        clear("ho")
        let key = try XCTUnwrap(engine.layout.key(.delete)).hitFrame
        press(CGPoint(x: min(key.midX, try XCTUnwrap(engine.layout.key(.character("l"))).hitFrame.maxX - 2), y: key.minY - 6))
        XCTAssertEqual(target.text, "hol")
    }

    /// A swipe that starts down there is still its word.
    func testASwipeFromJustAboveDeleteIsItsWord() throws {
        let delete = try XCTUnwrap(engine.layout.key(.delete)), a = try XCTUnwrap(engine.layout.key(.character("a")))
        clear("en ")
        let from = CGPoint(x: delete.frame.midX, y: delete.hitFrame.minY - 6), to = CGPoint(x: a.frame.midX, y: a.frame.midY)
        swipe((0...60).map { CGPoint(x: from.x + (to.x - from.x) * CGFloat($0) / 60, y: from.y + (to.y - from.y) * CGFloat($0) / 60) })
        XCTAssertEqual(target.text, "en la")
    }

    // MARK: "si" and "su"

    /// "su" ends one key from "si". A swipe that ends on the u is "su", one that ends on the i
    /// or between the two is "si", by far the commoner in a chat.
    func testASwipeThatEndsOnTheUIsStillSu() throws {
        let keys = engine.swipeKeys
        let s = try XCTUnwrap(keys.centres["s"]), u = try XCTUnwrap(keys.centres["u"]), i = try XCTUnwrap(keys.centres["i"])
        /// `share` of the way from u to i.
        func ending(_ share: CGFloat) -> [CGPoint] {
            let end = CGPoint(x: u.x + (i.x - u.x) * share, y: u.y)
            return (0...50).map { CGPoint(x: s.x + (end.x - s.x) * CGFloat($0) / 50, y: s.y + (end.y - s.y) * CGFloat($0) / 50) }
        }
        func read(_ share: CGFloat, after before: String) -> String {
            clear(before)
            swipe(ending(share))
            return String(target.text.dropFirst(before.count))
        }
        for before in ["", "con ", "en ", "vino con ", "no se "] {
            XCTAssertEqual(read(0, after: before), "su", "on the u after \"\(before)\"")
            XCTAssertEqual(read(-0.2, after: before), "su", "left of the u after \"\(before)\"")
            XCTAssertTrue(["si", "sí"].contains(read(1, after: before)), "on the i after \"\(before)\"")
        }
        for before in ["", "no se "] { XCTAssertEqual(read(0.5, after: before), "si", "between them after \"\(before)\"") }
        XCTAssertEqual(try typed("su casa "), "su casa ", "typed, it is what you typed")
        XCTAssertEqual(try typed("si "), "si ")
    }

    func testEverydayWordsKeepTheirSwipes() {
        for word in ["avisa", "había", "vez", "conseguí", "copado", "amiga", "sus", "así", "si", "sin"] {
            clear("que ")
            swipe(word)
            XCTAssertEqual(target.text, "que " + word)
        }
    }

    // MARK: The strip

    /// Typing a word's last letter gives its slot another word; a tap already on its way means
    /// the one it showed.
    func testATapRightAfterTheSlotMovedOnPicksTheWordItShowed() throws {
        func finish(_ word: String, wait: TimeInterval) throws -> (tapped: String, text: String)? {
            clear()
            try type(String(word.dropLast()))
            guard let slot = engine.suggestions.firstIndex(where: { $0.replacement == word }), slot > 0 else { return nil }
            try type(String(word.suffix(1)))
            guard engine.suggestions.indices.contains(slot), engine.suggestions[slot].replacement != word else { return nil }
            now += wait - 0.3
            let tapped = engine.suggestions[slot]
            engine.acceptSuggestion(tapped)
            return (tapped.replacement, target.text)
        }
        var seen = 0
        for word in ["another", "because", "people", "should", "about", "right", "think", "always", "never"] {
            guard let soon = try finish(word, wait: 0.35) else { continue }
            seen += 1
            XCTAssertEqual(soon.text, word + " ")
            let later = try XCTUnwrap(finish(word, wait: 1))
            XCTAssertEqual(later.text, later.tapped + " ", "a second later the strip has been read")
        }
        XCTAssertGreaterThan(seen, 2, "the slots move on for some of these words")
    }

    // MARK: Adaptive touch

    /// Taps on Spanish words say as much about where you aim as English ones, and a word
    /// swiped after a tapped one shows it stood as a tapped word does.
    func testAdaptiveTouchLearnsFromSpanishWordsAndBesideSwipes() throws {
        let touch = AdaptiveTouch(storage: .memory, settings: AdaptiveTouchSettings(defaults: defaults))
        engine.adaptiveTouch = touch
        func learned() -> Int { touch.model.contexts.reduce(0) { $0 + Int($1.weak) } }
        clear()
        try type("quiero hablar ")
        XCTAssertEqual(learned(), 6, "\"quiero\"")
        swipe("contigo")
        XCTAssertEqual(learned(), 12, "\"hablar\", once the swipe went in after it")
        clear()
        try type("qzxj ")
        swipe("contigo")
        XCTAssertEqual(learned(), 12, "no language has the word")
    }
}

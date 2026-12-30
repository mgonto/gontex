import XCTest
@testable import HEX

/// Leaning towards the words you use most: what is counted (`WordUseStore`,
/// `FullKeyboardEngine.wordWentIn`) and what it is worth (`WordLeans`).
@MainActor
final class WordUseTests: XCTestCase {
    private var directory: URL!
    private var defaults: UserDefaults!
    private var suite = ""

    override func setUpWithError() throws {
        suite = "word-use-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }

    private final class Clock { var day = 20_000.0 }

    private func store(_ clock: Clock = Clock()) -> WordUseStore {
        WordUseStore(directory: directory, settings: TypingJournalSettings(defaults: defaults), now: { clock.day * 86_400 })
    }

    private func english() throws -> TypingDecoderModel { try XCTUnwrap(TypingDecoderModel.bundled("en")) }

    private func leans(_ counts: [String: Int], models: [TypingDecoderModel]) -> WordLeans {
        WordLeans(uses: counts.mapValues { .init(score: Double($0), day: 10, times: $0) }, day: 10, models: models)
    }

    // MARK: The list

    func testCountsFadeByHalfEveryThirtyDaysAndKeepThePlainCount() {
        let clock = Clock()
        let store = store(clock)
        for _ in 0..<4 { store.note("Casa") }
        clock.day += 30
        XCTAssertEqual(store.uses["casa"]?.score(on: store.today) ?? 0, 2, accuracy: 1e-9)
        store.note("casa")
        XCTAssertEqual(store.uses["casa"]?.score(on: store.today) ?? 0, 3, accuracy: 1e-9)
        XCTAssertEqual(store.uses["casa"]?.times, 5)
    }

    func testTwoKeyboardsAddToOneList() throws {
        let first = store(), second = store()
        first.note("casa")
        second.note("casa")
        second.note("perro")
        first.save()
        second.save()
        XCTAssertEqual(second.uses.mapValues(\.times), ["casa": 2, "perro": 1])
        first.refresh()
        XCTAssertEqual(first.uses, second.uses)
        first.save()
        XCTAssertEqual(store().uses.mapValues(\.times), ["casa": 2, "perro": 1], "nothing new, nothing added twice")
        XCTAssertEqual(WordUseStore.mostUsed(1, in: directory, on: 20_000).map(\.word), ["casa"])
        let file = directory.appendingPathComponent(WordUseStore.fileName)
        XCTAssertEqual(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true, "it stays on this iPhone")
    }

    /// A swipe put right, counted beside the uses: fading the same way, added to by two
    /// keyboards, and read from a list written before corrections were counted.
    func testCorrectionsAreCountedBesideTheUses() throws {
        let clock = Clock()
        let first = store(clock), second = store(clock)
        for _ in 0..<2 { first.noteCorrection(to: "si", from: ["su"]) }
        second.noteCorrection(to: "si", from: ["su", "así"])
        second.note("si")
        first.save()
        second.save()
        let read = store(clock)
        XCTAssertEqual(read.uses["si"]?.fixed, 3)
        XCTAssertEqual(read.uses["si"]?.times, 1)
        XCTAssertNil(read.uses["si"]?.rejected)
        XCTAssertEqual(read.uses["su"]?.rejected, 3)
        XCTAssertEqual(read.uses["su"]?.times, 0, "taken back is not used")
        XCTAssertEqual(read.uses["así"]?.rejected, 1)
        XCTAssertEqual(WordUseStore.mostUsed(5, in: directory, on: 20_000).map(\.word), ["si"], "a word never used is no most-used word")
        clock.day += 30
        XCTAssertEqual(read.uses["si"]?.fixed(on: read.today) ?? 0, 1.5, accuracy: 1e-9)
        read.note("su")
        XCTAssertEqual(read.uses["su"]?.rejected ?? 0, 1.5, accuracy: 1e-9, "faded to the day it was last counted on")

        let old = directory.appendingPathComponent("old")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try Data(#"{"casa":{"score":3,"day":20000,"times":3}}"#.utf8).write(to: old.appendingPathComponent(WordUseStore.fileName))
        let before = WordUseStore(directory: old, settings: TypingJournalSettings(defaults: defaults), now: { 20_000 * 86_400 })
        XCTAssertEqual(before.uses["casa"], WordUseStore.Use(score: 3, day: 20_000, times: 3))
        XCTAssertEqual(before.uses["casa"]?.fixed(on: 20_000), 0)
    }

    func testTheListKeepsTheMostUsedWords() {
        let store = store()
        for n in 0..<WordUseStore.maxWords { store.note("w\(n)") }
        for _ in 0..<2 { store.note("casa") }
        store.save()
        XCTAssertEqual(store.uses.count, WordUseStore.maxWords)
        XCTAssertEqual(store.uses["casa"]?.times, 2)
    }

    func testDeleteWhatHexLearnedErasesTheListHereAndInAnotherKeyboard() {
        let store = store()
        store.note("casa")
        store.save()
        store.note("perro")
        TypingJournal.delete(in: directory, settings: TypingJournalSettings(defaults: defaults))
        XCTAssertTrue(WordUseStore.load(from: directory.appendingPathComponent(WordUseStore.fileName)).isEmpty)
        store.save()
        XCTAssertTrue(store.uses.isEmpty)
        XCTAssertTrue(WordUseStore.load(from: directory.appendingPathComponent(WordUseStore.fileName)).isEmpty, "what it still held is not written back")
        store.refresh()
        store.note("gato")
        store.save()
        XCTAssertEqual(self.store().uses.mapValues(\.times), ["gato": 1])
    }

    /// No switch of its own: the keyboard counts while Learn how I type is on, as it is
    /// until turned off, and lets go of the list when it is turned off.
    func testTheKeyboardCountsWhileLearnHowITypeIsOn() {
        let settings = TypingJournalSettings()
        let wasOn = settings.isEnabled
        defer {
            settings.isEnabled = wasOn
            _ = WordUseStore.shared(enabled: false)
        }
        settings.isEnabled = true
        let target = FixtureTextTarget()
        let view = FullKeyboardView(model: KeyboardViewModel(), target: target)
        view.syncSettings()
        XCTAssertNotNil(view.engine.wordUse.store)
        XCTAssertNotNil(view.engine.autocorrect.wordLeans)
        settings.isEnabled = false
        view.syncSettings()
        XCTAssertNil(view.engine.wordUse.store)
        XCTAssertNil(view.engine.autocorrect.wordLeans)
        XCTAssertNil(WordUseStore.shared)
    }

    // MARK: What stands

    /// Types `text` on a keyboard that counts, and what it counted.
    private func counted(
        _ text: String, journal: Bool = true, counts: Bool = true, configure: (FixtureTextTarget) -> Void = { _ in },
        then more: (FullKeyboardEngine) -> Void = { _ in }
    ) throws -> [String: Int] {
        let target = FixtureTextTarget()
        target.autocapitalizationType = UITextAutocapitalizationType.none
        configure(target)
        let engine = FullKeyboardEngine(
            suggestionExecution: .immediate, target: target,
            autocorrect: AutocorrectEngine(learnedWords: LearnedWordsStore(defaults: defaults))
        )
        engine.width = 393
        engine.journal = journal ? TypingJournal(directory: directory, settings: TypingJournalSettings(defaults: defaults)) : nil
        let store = store()
        engine.setWordUse(counts ? store : nil, models: [try english()])
        engine.configureForField()
        type(text, on: engine)
        more(engine)
        return store.uses.mapValues(\.times)
    }

    private func type(_ text: String, on engine: FullKeyboardEngine) {
        for ch in text {
            let kind: KeyKind = switch ch {
            case " ": .space
            case "<": .delete
            default: .character(String(ch))
            }
            guard let key = engine.layout.key(kind) else { XCTFail("no key for \(ch)"); continue }
            let point = CGPoint(x: key.frame.midX, y: key.frame.midY)
            engine.touchBegan(id: 1, at: point)
            engine.touchEnded(id: 1, at: point)
        }
    }

    func testAWordCountsOnceTheNextOneFollowsIt() throws {
        XCTAssertEqual(try counted("send the house "), ["send": 1, "the": 1], "nothing follows the last word")
        XCTAssertEqual(try counted("the the the "), ["the": 2])
    }

    func testAWordErasedOrTypedOverDoesNotCount() throws {
        XCTAssertEqual(try counted("the house <<<<<<dog is "), ["the": 1, "dog": 1], "the word before it counts once")
    }

    func testOnlyEverydayWordsCount() throws {
        XCTAssertEqual(try counted("the zorblatix is a dog "), ["the": 1, "is": 1], "no word of your own, no single letter")
        XCTAssertEqual(try counted("the shit is "), ["the": 1], "nor one Hex never suggests")
    }

    func testNothingCountsWhereLearnHowITypeMayNotLearn() throws {
        XCTAssertEqual(try counted("send the house ", journal: false), [:])
        XCTAssertEqual(try counted("send the house ", counts: false), [:])
        XCTAssertEqual(try counted("send the house ", configure: { $0.isSecureTextEntry = true }), [:])
        XCTAssertEqual(try counted("send the house ", configure: { $0.textContentType = .username }), [:])
        XCTAssertEqual(try counted("send the house ", configure: { $0.autocorrectionType = .no }), [:])
    }

    func testAWordLeftBehindByTheCursorDoesNotCount() throws {
        XCTAssertEqual(try counted("the house ", then: { engine in
            engine.forgetTextAroundKeys()
            self.type("is it ", on: engine)
        }), ["the": 1, "is": 1])
    }

    func testAPickedWordCounts() throws {
        XCTAssertEqual(try counted("the ", then: { engine in
            engine.insertPicked("house")
            self.type("is ", on: engine)
        }), ["the": 1, "house": 1])
    }

    func testTheWordBetweenTwoPlacesInTheText() {
        XCTAssertEqual(FullKeyboardEngine.word(between: "", and: "hola "), "hola")
        XCTAssertEqual(FullKeyboardEngine.word(between: "hola ", and: "hola que, "), "que")
        XCTAssertNil(FullKeyboardEngine.word(between: "hola ", and: "hola "), "the same place: nothing new")
        XCTAssertNil(FullKeyboardEngine.word(between: "", and: "hola que "), "two words")
        XCTAssertNil(FullKeyboardEngine.word(between: "", and: "hola."), "no space: part of an address")
        XCTAssertNil(FullKeyboardEngine.word(between: "ver ", and: "ver gon.to "), "an address")
        let long = String(repeating: "a", count: 60) + " "
        let tail = String(long.suffix(FullKeyboardEngine.WordUse.tailLength))
        XCTAssertEqual(FullKeyboardEngine.word(between: tail, and: "a" + long + "que "), "que")
    }

    // MARK: What it is worth

    func testAWordGainsMoreTheMoreYouUseItUpToTheCap() throws {
        let model = try english()
        func nats(_ count: Int, _ word: String = "people") -> Double { leans([word: count], models: [model]).nats(for: word) }
        XCTAssertEqual(nats(2), 0, "twice is no habit")
        XCTAssertGreaterThan(nats(3), 0)
        XCTAssertGreaterThan(nats(4), nats(3))
        XCTAssertEqual(nats(10_000), WordLeans.cap)
        XCTAssertLessThan(nats(3, "the"), 0.05, "what everyone says often gains little")
        XCTAssertEqual(leans(["don't": 50], models: [model]).nats(for: "don't"), 0)
        XCTAssertEqual(leans(["zorblatix": 50], models: [model]).nats(for: "zorblatix"), 0)
    }

    private func reading(_ text: String, geo: Double, lm: Double) -> SwipeDecoder.Candidate {
        SwipeDecoder.Candidate(text: text, cost: geo + lm, geo: geo, lm: lm)
    }

    func testAnUnclearSwipeLeansAndAClearOneDoesNot() throws {
        let model = try english()
        let leans = leans(["avenue": 200], models: [model])
        let near = [reading("venue", geo: 1, lm: 9), reading("avenue", geo: 1.5, lm: 9)]
        XCTAssertEqual(leans.leaned(near).map(\.text), ["avenue", "venue"])
        let clear = [reading("venue", geo: 1, lm: 9), reading("avenue", geo: 1 + WordLeans.window + 0.1, lm: 7.5)]
        XCTAssertEqual(leans.leaned(clear), clear, "the path says which")
        let far = [reading("venue", geo: 1, lm: 5), reading("avenue", geo: 1.5, lm: 9)]
        XCTAssertEqual(leans.leaned(far).map(\.text), ["venue", "avenue"], "four nats are no near tie")
        XCTAssertEqual(self.leans([:], models: [model]).leaned(near), near)
    }

    /// Nine days of Record typing logs: a swipe typed "su" eight times, it was put right to
    /// "si" seven and kept in none. The word you put swipes right to gains and the word you
    /// keep taking back loses, where the finger fits both about as well.
    func testASwipeYouKeepPuttingRightReadsAsTheWordYouMeant() throws {
        let models = [try english(), try XCTUnwrap(TypingDecoderModel.bundled("es-vos"))]
        func leans(_ uses: [String: WordUseStore.Use]) -> WordLeans { WordLeans(uses: uses, day: 10, models: models) }
        let corrected = leans([
            "si": .init(score: 5, day: 10, times: 5, fixed: 3),
            "su": .init(score: 0, day: 10, times: 0, rejected: 3),
        ])
        XCTAssertEqual(corrected.correctionNats(for: "Si"), log(4), accuracy: 1e-9)
        XCTAssertEqual(corrected.correctionNats(for: "su"), -log(4), accuracy: 1e-9)
        XCTAssertEqual(corrected.correctionNats(for: "casa"), 0)
        let swipe = [reading("su", geo: 2, lm: 7.67), reading("si", geo: 4.4, lm: 7.17), reading("así", geo: 9, lm: 7.8)]
        XCTAssertEqual(swipe.map(\.text), ["su", "si", "así"])
        XCTAssertEqual(corrected.leaned(swipe).map(\.text), ["si", "su", "así"])
        let clear = [reading("su", geo: 2, lm: 7.67), reading("si", geo: 2 + WordLeans.correctionWindow + 0.1, lm: 3)]
        XCTAssertEqual(corrected.leaned(clear).map(\.text), ["si", "su"], "su still loses: the finger fits it, and you never keep it")
        XCTAssertEqual(leans(["si": .init(score: 5, day: 10, times: 5, fixed: 3)]).leaned(clear), clear, "past the window si gains nothing")

        // Once is a little; a word taken back as often as it was kept loses nothing.
        XCTAssertEqual(leans(["si": .init(score: 0, day: 10, times: 0, fixed: 1)]).correctionNats(for: "si"), log(2), accuracy: 1e-9)
        XCTAssertEqual(leans(["su": .init(score: 3, day: 10, times: 3, rejected: 3)]).correctionNats(for: "su"), 0)
        XCTAssertEqual(leans(["su": .init(score: 1, day: 10, times: 1, rejected: 3)]).correctionNats(for: "su"), -log(3), accuracy: 1e-9)
        // A month and more later one correction has faded past counting.
        XCTAssertEqual(WordLeans(uses: ["si": .init(score: 0, day: 10, times: 0, fixed: 1)], day: 45, models: models).correctionNats(for: "si"), 0)
    }

    /// The lean settles which word a slip meant; it never makes one of a word typed right.
    func testTheLeanNeverChangesAWordTypedRightNorMakesANewFix() throws {
        let model = try english()
        let layout = KeyboardLayout(width: 402, language: .english)
        let keys = try XCTUnwrap(TypingDecoder.Keys(layout: layout))
        func decide(_ typed: String, valid: Bool, _ counts: [String: Int]?) throws -> TypingDecoder.Decision? {
            var decoder = TypingDecoder(model: model)
            decoder.leans = counts.map { leans($0, models: [model]) }
            let taps = typed.map { keys.centres[$0]! }
            return decoder.decide(taps: taps, typed: typed, previous: nil, literalIsValid: valid, keys: keys)
        }
        let used = Dictionary(uniqueKeysWithValues: ["house", "horse", "that", "than", "then", "form", "from", "there"].map { ($0, 500) })
        for word in ["mouse", "hose", "worse", "chat", "thin", "them", "firm", "where"] {
            XCTAssertEqual(try decide(word, valid: true, used)?.replacement, try decide(word, valid: true, nil)?.replacement, word)
        }
        for typed in ["zorblatix", "qzxv", "hexly", "brlnk"] {
            XCTAssertEqual(try decide(typed, valid: false, used)?.replacement == nil, try decide(typed, valid: false, nil)?.replacement == nil, typed)
        }
    }

    func testCompletionsBringUpAWordYouUse() throws {
        let model = try english()
        func offered(_ counts: [String: Int]?, allowing: @escaping (String) -> Bool = { _ in true }) -> [String] {
            model.completions(of: "ho", after: nil, allowing: allowing, leans: counts.map { leans($0, models: [model]) })
        }
        XCTAssertEqual(offered(nil), ["how", "however"])
        XCTAssertEqual(offered([:]), offered(nil))
        XCTAssertEqual(offered(["home": 500]), ["home", "how"])
        XCTAssertEqual(offered(["home": 500], allowing: { $0 != "home" }), offered(nil), "never one the strip may not show")
        XCTAssertEqual(offered(["zorblatix": 500]), offered(nil))
    }
}

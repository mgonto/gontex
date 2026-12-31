import UIKit
import XCTest
@testable import HEX

extension FullKeyboardEngineTests {
    /// `language`'s keys with `others` read beside it (Swipe in all
    /// languages), the first of them bilingual autocorrect's second language
    /// (`engine.partnerLanguage`); with none, a swipe reads only the keys' own language, as
    /// before.
    func multilingualSwipeKeyboard(
        _ text: String = "", language: KeyboardLanguage = .english, others: [KeyboardLanguage] = [.spanish]
    ) throws -> (FixtureTextTarget, KeyboardKeyPlaneView) {
        let field = FixtureTextTarget(text: text)
        field.autocapitalizationType = UITextAutocapitalizationType.none
        let keys = FullKeyboardEngine(
            suggestionExecution: .immediate,
            target: field,
            autocorrect: AutocorrectEngine(learnedWords: LearnedWordsStore(defaults: defaults))
        )
        keys.width = 390
        // English and Español share the first one's keys (`KeyboardLanguageList.layout`).
        if language == .spanish, others.first == .english { keys.layoutLanguage = .english }
        keys.language = language
        keys.partnerLanguage = others.first
        keys.configureForField()
        let plane = KeyboardKeyPlaneView(engine: keys)
        plane.swipe = SwipeTyping(
            engine: keys,
            model: try XCTUnwrap(TypingDecoderModel.bundled(language.rawValue)),
            others: try others.map { try XCTUnwrap(TypingDecoderModel.bundled($0.rawValue)) }
        )
        return (field, plane)
    }

    /// English keys with Español read beside them, or with `both` false only English.
    func bilingualSwipeKeyboard(
        _ text: String = "", language: KeyboardLanguage = .english, partner: KeyboardLanguage = .spanish, both: Bool = true
    ) throws -> (FixtureTextTarget, KeyboardKeyPlaneView) {
        let (field, plane) = try multilingualSwipeKeyboard(text, language: language, others: both ? [partner] : [])
        // Bilingual autocorrect has its second language whether or not a swipe reads it.
        plane.engine.partnerLanguage = partner
        return (field, plane)
    }

    /// What a swipe through `word`'s keys types after `text`.
    func bilingualSwipe(
        _ word: String, after text: String = "", language: KeyboardLanguage = .english, partner: KeyboardLanguage = .spanish,
        both: Bool = true
    ) throws -> String {
        let (field, plane) = try bilingualSwipeKeyboard(text, language: language, partner: partner, both: both)
        swipe(word, on: plane)
        return String(field.text.dropFirst(text.count)).trimmingCharacters(in: .whitespaces)
    }

    /// One QWERTY keyboard swipes in English and Spanish without the space bar's switch: the
    /// path is read against both word lists, whichever language the space bar shows. Before,
    /// a Spanish word swiped on the English keyboard came out as the nearest English one
    /// ("hola" as "holds") until the space bar was swiped to Español, and back again.
    func testOneKeyboardSwipesInBothLanguages() throws {
        for word in ["hola", "gracias", "quiero", "mañana", "trabajo", "hello", "thanks", "tomorrow", "because", "people"] {
            XCTAssertEqual(try bilingualSwipe(word), word, "English shown on the space bar")
            XCTAssertEqual(try bilingualSwipe(word, language: .spanish, partner: .english), word, "Español shown")
        }
        XCTAssertNotEqual(try bilingualSwipe("hola", both: false), "hola", "off, only the keys' own language is read")
        XCTAssertEqual(try bilingualSwipe("hello", both: false), "hello")
    }

    /// Whole sentences in either language, and one that changes language halfway, on the
    /// same keyboard.
    func testSentencesInEitherLanguageOnOneKeyboard() throws {
        for sentence in [
            "mañana tengo una reunión con el equipo de marketing para hablar del proyecto",
            "the meeting was great and we should talk again next week about the price",
            "gracias por la ayuda nos vemos el lunes en la oficina",
            "sounds good let me know when you are ready and we can start",
            "che mañana tenemos que hablar con el cliente about the pricing and the roadmap",
        ] {
            let (field, plane) = try bilingualSwipeKeyboard()
            for word in sentence.split(separator: " ") { swipe(String(word), on: plane) }
            XCTAssertEqual(field.text, sentence)
        }
    }

    /// A path both languages have a word for ("decisión" and "decision" cross the same keys)
    /// goes to the language of the words before it.
    func testTheWordsBeforeDecideBetweenTheLanguages() throws {
        for (spanish, english) in [("decisión", "decision"), ("opinión", "opinion"), ("versión", "version"), ("profesional", "professional")] {
            XCTAssertEqual(try bilingualSwipe(english, after: "creo que la "), spanish)
            XCTAssertEqual(try bilingualSwipe(spanish, after: "i think the "), english)
        }
    }

    /// With no words to go on (a new message), the language of what was just swiped carries
    /// over, so the next message starts in the language of the last.
    func testAnEmptyFieldKeepsTheLanguageOfWhatWasSwipedBefore() throws {
        let english = try XCTUnwrap(TypingDecoderModel.bundled("en")), spanish = try XCTUnwrap(TypingDecoderModel.bundled("es"))
        var carried = [0.0]
        for word in ["hola", "como", "estas", "quiero", "saber"] {
            let leans = SwipeLanguageMix.resolved(
                context: SwipeLanguageMix.leans(before: "", own: english, others: [spanish]), carried: carried
            )
            carried = SwipeLanguageMix.carried(after: word, leans: leans, own: english, others: [spanish])
        }
        XCTAssertGreaterThan(carried[0], 1, "Spanish words lean to Spanish")
        let next = SwipeLanguageMix.penalties(leans: SwipeLanguageMix.resolved(context: nil, carried: carried))
        XCTAssertLessThan(next[1], next[0], "the next message starts in Spanish")
        XCTAssertEqual(SwipeLanguageMix.resolved(context: nil, carried: [4]), [4 * SwipeLanguageMix.carryShare])
    }

    func testLanguageLeanReadsTheWordsBeforeTheCursor() throws {
        let english = try XCTUnwrap(TypingDecoderModel.bundled("en")), spanish = try XCTUnwrap(TypingDecoderModel.bundled("es"))
        XCTAssertGreaterThan(SwipeLanguageMix.lean(of: "hola", own: english, other: spanish), 0)
        XCTAssertLessThan(SwipeLanguageMix.lean(of: "thanks", own: english, other: spanish), 0)
        XCTAssertEqual(SwipeLanguageMix.lean(of: "qzxv", own: english, other: spanish), 0, "a word neither has says nothing")
        XCTAssertNil(SwipeLanguageMix.leans(before: "", own: english, others: [spanish]))
        XCTAssertNil(SwipeLanguageMix.leans(before: "  ", own: english, others: [spanish]))
        let inSpanish = try XCTUnwrap(SwipeLanguageMix.leans(before: "creo que tenemos que ", own: english, others: [spanish]))
        let inEnglish = try XCTUnwrap(SwipeLanguageMix.leans(before: "i think that we should ", own: english, others: [spanish]))
        XCTAssertGreaterThan(inSpanish[0], 1)
        XCTAssertLessThan(inEnglish[0], -1)

        let even = SwipeLanguageMix.penalties(leans: [0])
        XCTAssertLessThan(even[0], even[1], "the keyboard's own language starts ahead")
        XCTAssertLessThan(SwipeLanguageMix.penalties(leans: inSpanish)[1], SwipeLanguageMix.penalties(leans: inSpanish)[0])
        XCTAssertLessThan(SwipeLanguageMix.penalties(leans: inEnglish)[0], SwipeLanguageMix.penalties(leans: inEnglish)[1])
        XCTAssertLessThanOrEqual(SwipeLanguageMix.penalties(leans: [4])[0], SwipeLanguageMix.maxPenalty, "capped, so the path still decides")

        // Deep in one language the other pays more, and still no more than a cap.
        let settled = SwipeLanguageMix.settledLean
        XCTAssertEqual(SwipeLanguageMix.penalties(leans: [settled - 0.1])[0], SwipeLanguageMix.maxPenalty)
        XCTAssertEqual(SwipeLanguageMix.penalties(leans: [SwipeLanguageMix.leanClamp])[0], SwipeLanguageMix.settledPenalty)
        XCTAssertEqual(SwipeLanguageMix.penalties(leans: [-SwipeLanguageMix.leanClamp])[1], SwipeLanguageMix.settledPenalty)
        XCTAssertEqual(SwipeLanguageMix.penalties(leans: [100])[0], SwipeLanguageMix.settledPenalty)
        XCTAssertLessThan(SwipeLanguageMix.penalties(leans: [SwipeLanguageMix.leanClamp])[1], 0.01, "the language it settled in pays nothing")
        // Six words of one language alone do not settle it: the swipes before them must agree.
        XCTAssertLessThan(abs(inSpanish[0]), settled)
        XCTAssertLessThan(
            abs(try XCTUnwrap(SwipeLanguageMix.leans(before: "creo que tenemos que hablar mañana porque ", own: english, others: [spanish]))[0]),
            settled
        )

        // A near tie between a word of each language goes to the settled one.
        func candidate(_ text: String, _ cost: Double) -> SwipeDecoder.Candidate {
            SwipeDecoder.Candidate(text: text, cost: cost, geo: cost - 5, lm: 5, lmWeight: 1, isOwnWord: false)
        }
        let own = [candidate("it", 10)], other = [candidate("ir", 13)]
        XCTAssertEqual(SwipeLanguageMix.merge(own: own, others: [other], leans: [5], limit: 2).first?.candidate.text, "it")
        XCTAssertEqual(SwipeLanguageMix.merge(own: own, others: [other], leans: [6], limit: 2).first?.candidate.text, "ir")
        // A path that fits only the other language's word still types it.
        XCTAssertEqual(
            SwipeLanguageMix.merge(own: [candidate("deploy", 10)], others: [[candidate("desplomó", 16)]], leans: [6], limit: 2)
                .first?.candidate.text,
            "deploy"
        )
    }

    /// With one other language a reading pays the logistic in its lean less the keyboard's
    /// head start, as when two languages were all a swipe read; with more, each language's
    /// share of a softmax over them.
    func testEachLanguagePaysByItsShareOfTheLeans() throws {
        func softplus(_ x: Double) -> Double { log1p(exp(x)) }
        for lean in [-3.0, -0.4, 0, 0.5, 1.2, 4] {
            let two = SwipeLanguageMix.penalties(leans: [lean])
            XCTAssertEqual(two[0], min(SwipeLanguageMix.maxPenalty, softplus(lean - SwipeLanguageMix.ownBias)), accuracy: 1e-9)
            XCTAssertEqual(two[1], min(SwipeLanguageMix.maxPenalty, softplus(SwipeLanguageMix.ownBias - lean)), accuracy: 1e-9)
        }
        let three = SwipeLanguageMix.penalties(leans: [1, -1])
        XCTAssertEqual(three.count, 3)
        XCTAssertLessThan(three[1], three[0], "the words before lean to the second language")
        XCTAssertLessThan(three[0], three[2], "and away from the third")
        XCTAssertEqual(three.prefix(2).map { exp(-$0) }.reduce(0, +) + exp(-(log(exp(0.5) + exp(1) + exp(-1)) + 1)), 1, accuracy: 1e-9,
                       "uncapped, the shares add up to one")

        let english = try XCTUnwrap(TypingDecoderModel.bundled("en")), spanish = try XCTUnwrap(TypingDecoderModel.bundled("es"))
        let french = try XCTUnwrap(TypingDecoderModel.bundled("fr"))
        let inFrench = try XCTUnwrap(SwipeLanguageMix.leans(before: "je pense que nous devons ", own: english, others: [spanish, french]))
        XCTAssertEqual(inFrench.count, 2)
        XCTAssertGreaterThan(inFrench[1], inFrench[0], "French words lean to French more than to Spanish")
        let pays = SwipeLanguageMix.penalties(leans: inFrench)
        XCTAssertLessThan(pays[2], pays[1])
        XCTAssertLessThan(pays[2], pays[0])
    }

    func testMergedReadingsKeepOneOfEachWord() throws {
        func candidate(_ text: String, _ cost: Double) -> SwipeDecoder.Candidate {
            SwipeDecoder.Candidate(text: text, cost: cost, geo: cost - 5, lm: 5, lmWeight: 1, isOwnWord: false)
        }
        let own = [candidate("son", 10), candidate("soon", 12)]
        let merged = SwipeLanguageMix.merge(own: own, others: [[candidate("son", 9), candidate("sin", 11)]], leans: [0], limit: 5)
        XCTAssertEqual(merged.map(\.candidate.text), ["son", "sin", "soon"])
        XCTAssertEqual(merged.map(\.language), [1, 1, 0], "of a word both read, the cheaper stays")
        let alone = SwipeLanguageMix.merge(own: own, others: [[]], leans: [3], limit: 5)
        XCTAssertEqual(alone.map(\.candidate), own, "nothing from another language: the keyboard's own readings as they were")

        let three = SwipeLanguageMix.merge(
            own: own, others: [[candidate("sin", 11)], [candidate("son", 8.5), candidate("sont", 9)]], leans: [0, 0], limit: 5
        )
        XCTAssertEqual(three.map(\.candidate.text), ["son", "sont", "sin", "soon"])
        XCTAssertEqual(three.map(\.language), [2, 2, 1, 0], "each reading keeps the language that read it best")

        // One of your own words another language reads cheaper: your spelling, at its price.
        var mine = candidate("TODO", 14)
        mine.isOwnWord = true
        let theirs = [candidate("todo", 8)]
        let priced = SwipeLanguageMix.merge(own: [mine, candidate("toro", 12)], others: [theirs], leans: [0], limit: 5)
        XCTAssertEqual(priced.map(\.candidate.text), ["TODO", "toro"])
        XCTAssertEqual(priced.map(\.language), [1, 0], "read best by the other language, whose rules it answers to")
        XCTAssertEqual(priced.first?.candidate.isOwnWord, true)
        let unmixed = try XCTUnwrap(SwipeLanguageMix.merge(own: [], others: [theirs], leans: [0], limit: 5).first)
        XCTAssertEqual(try XCTUnwrap(priced.first).candidate.cost, unmixed.candidate.cost, accuracy: 1e-9, "as that language has the word")
        mine.cost = 7
        let kept = SwipeLanguageMix.merge(own: [mine], others: [theirs], leans: [0], limit: 5)
        XCTAssertEqual(kept.map(\.candidate.text), ["TODO"])
        XCTAssertEqual(kept.map(\.language), [0], "cheaper as your own word: the keyboard's reading, as before")
    }

    /// Record typing logs (iPhone Duo, English keys with Español read beside them): "todo"
    /// swiped four times in a row came out a Contacts name, "rodó", "tosió" and "toro"; "el"
    /// came out "we'll", "las" "léase" and "la", "para" "pasea", "somos" "átomos" and
    /// "stomped". Each is also one of the person's own words, from Contacts or learned
    /// ("TODO", "El", "Somos", "las", "para"). An own word was kept at a rare word's price and
    /// Español's reading of the same path dropped, so the commonest Spanish words lost to
    /// their neighbours; and a swipe types none of your words in capitals, but looked for
    /// the lowercase one only in the keyboard's own list, which has no "todo". Replayed
    /// through both decoders, the day's swipes read each of those words first without the
    /// own words and as the phone did with them. With the old rule this test's sentence
    /// came out "Somos todo parra él cliente de la personas".
    func testAWordOfYourOwnIsSwipedAsTheEverydayWordAnotherLanguageHas() throws {
        let english = try XCTUnwrap(TypingDecoderModel.bundled("en")), spanish = try XCTUnwrap(TypingDecoderModel.bundled("es"))
        for word in ["todo", "somos", "las", "para"] {
            XCTAssertNil(english.index(of: word), "\(word) is no English word")
            XCTAssertNotNil(spanish.index(of: word))
        }
        let own = ["TODO", "El", "Somos", "las", "para"].map { (userInput: $0, documentText: $0) }
        for autoCapitalizes in [true, false] {
            let (field, plane) = try multilingualSwipeKeyboard("creo que ")
            plane.engine.autoCapitalizes = autoCapitalizes
            plane.engine.autocorrect.loadLexiconEntries(own)
            let mode = "Auto-capitalization \(autoCapitalizes ? "on" : "off")"
            for word in ["somos", "todo", "para", "el", "cliente", "de", "las", "personas"] {
                swipe(word, on: plane)
                if own.contains(where: { $0.userInput.lowercased() == word }) {
                    XCTAssertEqual(plane.engine.swipeReadingRules[word]?.language, .spanish, "\(word) is read as Español's, \(mode)")
                }
            }
            XCTAssertEqual(field.text, "creo que somos todo para el cliente de las personas", mode)
        }
        // Your word in capitals is still yours with caps lock, and a word no other language
        // has is still swiped as yours.
        let (locked, capsKeys) = try multilingualSwipeKeyboard()
        capsKeys.engine.autocorrect.loadLexiconEntries(own + [(userInput: "zephyrterm", documentText: "zephyrterm")])
        swipe("zephyrterm", on: capsKeys)
        XCTAssertEqual(locked.text, "zephyrterm")
        tap(.shift, on: capsKeys)
        tap(.shift, on: capsKeys)
        swipe("todo", on: capsKeys)
        XCTAssertEqual(locked.text, "zephyrterm TODO", "caps lock")

        let autocorrect = capsKeys.engine.autocorrect
        XCTAssertEqual(autocorrect.readingsOfferingOwnCapitals(["TODO", "toro"], capsLock: false, model: english), ["toro", "TODO"],
                       "English alone has no \"todo\" to put in")
        XCTAssertEqual(autocorrect.readingsOfferingOwnCapitals(["TODO", "toro"], capsLock: false, model: english, others: [spanish]),
                       ["todo", "TODO", "toro"])
        XCTAssertEqual(autocorrect.readingsOfferingOwnCapitals(["TODO", "toro"], capsLock: true, model: english, others: [spanish]),
                       ["TODO", "toro"])
    }

    /// Three languages on one keyboard: a word only one of them has is read in it, whichever
    /// the keys' own language is, and the words before decide for a path several can read.
    func testOneKeyboardSwipesInEveryChosenLanguage() throws {
        let words: [(KeyboardLanguage, [String])] = [
            (.english, ["hello", "thanks", "tomorrow", "because"]),
            (.spanish, ["hola", "gracias", "quiero", "trabajo"]),
            (.french, ["bonjour", "merci", "maintenant", "toujours", "beaucoup"]),
        ]
        for (keys, others) in [(KeyboardLanguage.english, [KeyboardLanguage.spanish, .french]), (.spanish, [.english, .french])] {
            for (language, list) in words {
                for word in list {
                    let (field, plane) = try multilingualSwipeKeyboard(language: keys, others: others)
                    swipe(word, on: plane)
                    XCTAssertEqual(field.text.trimmingCharacters(in: .whitespaces), word, "\(language.rawValue) on \(keys.rawValue) keys")
                }
            }
        }
        for sentence in [
            "je pense que nous devons parler avec le client",
            "creo que tenemos que hablar con el cliente",
            "i think that we should talk with the client",
        ] {
            let (field, plane) = try multilingualSwipeKeyboard(others: [.spanish, .french])
            for word in sentence.split(separator: " ") { swipe(String(word), on: plane) }
            XCTAssertEqual(field.text, sentence)
        }
        // Read in two languages, French is not: its words come out as the nearest of the two.
        let (field, plane) = try multilingualSwipeKeyboard()
        swipe("bonjour", on: plane)
        XCTAssertNotEqual(field.text.trimmingCharacters(in: .whitespaces), "bonjour")
    }

    /// A word one language's keyboard never offers and another's uses every day is still read
    /// in the other: each reading answers to its own language's list, as on that language's
    /// own keyboard. Español's "con" is French's swear word, and its "negro" English's slur.
    func testAWordIsBlockedOnlyInTheLanguageThatBlocksIt() throws {
        XCTAssertNotNil(OffensiveWords.bundled("fr").kind(of: "con"))
        XCTAssertNil(OffensiveWords.bundled("es").kind(of: "con"))
        for (keys, others) in [
            (KeyboardLanguage.english, [KeyboardLanguage.spanish, .french]), (.french, [.spanish]), (.spanish, [.french]),
        ] {
            let (field, plane) = try multilingualSwipeKeyboard("tenemos que hablar ", language: keys, others: others)
            swipe("con", on: plane)
            XCTAssertEqual(field.text, "tenemos que hablar con", "\(keys.rawValue) keys")
        }
        // French alone has no "con" to offer.
        let (french, frenchOnly) = try multilingualSwipeKeyboard("il est ", language: .french, others: [])
        swipe("con", on: frenchOnly)
        XCTAssertNotEqual(french.text, "il est con")
        XCTAssertEqual(OffensiveWords.bundled("en").kind(of: "negro"), .slur)
        let (field, plane) = try multilingualSwipeKeyboard("el gato ")
        swipe("negro", on: plane)
        XCTAssertEqual(field.text, "el gato negro")
        let (alone, englishOnly) = try multilingualSwipeKeyboard("the ", others: [])
        swipe("negro", on: englishOnly)
        XCTAssertNotEqual(alone.text, "the negro")
    }

    /// A reading in a third language is cased by that language's own rules, as the second's
    /// is by bilingual autocorrect's: mid-sentence it keeps the lowercase it has there.
    func testAThirdLanguagesReadingIsCasedByItsOwnRules() throws {
        let (field, plane) = try multilingualSwipeKeyboard("nous sommes ", others: [.spanish, .french])
        plane.engine.autoCapitalizes = true
        swipe("toujours", on: plane)
        XCTAssertEqual(field.text, "nous sommes toujours")
        XCTAssertNotNil(plane.engine.swipeReadingRules["toujours"], "read by French's list")
        XCTAssertEqual(plane.engine.swipeReadingRules["toujours"]?.language, .french)
        XCTAssertFalse(plane.engine.swipeReadingRules["toujours"] === plane.engine.autocorrect.partner, "Español is the second language")
    }

    /// The keyboard reads Labs switches from the shared defaults, as every test's keyboard
    /// does: `body` runs with `values` there, and they are left as found, unset included.
    private func withSharedSettings(_ values: [String: Bool], _ body: () throws -> Void) rethrows {
        let shared = KeyboardBridge.sharedDefaults
        let stored = values.keys.map { ($0, shared?.object(forKey: $0)) }
        defer {
            for (key, value) in stored {
                if let value { shared?.set(value, forKey: key) } else { shared?.removeObject(forKey: key) }
            }
        }
        for (key, value) in values { shared?.set(value, forKey: key) }
        try body()
    }

    /// The keyboard itself, with English and Español chosen: one keyboard for both, the first
    /// language leading, whose space bar says "Multi" and switches nothing. With one language,
    /// or Swipe typing off, a language at a time as ever.
    func testTheLanguagesThatSwipeAreOneKeyboard() throws {
        // The Labs switch it had is gone: one left off changes nothing.
        try withSharedSettings(["experiments.swipeAllLanguages": false, "experiments.swipeMoreLanguages": true]) {
            let languages = LanguageSettings(defaults: defaults)
            languages.keyboardLanguages = [.english, .spanish]
            languages.currentKeyboardLanguage = .spanish

            // With Español last switched to: English, the first chosen, leads all the same,
            // and is the language dictation follows (Switch dictation too).
            let field = FixtureTextTarget()
            field.autocapitalizationType = UITextAutocapitalizationType.none
            let view = FullKeyboardView(model: KeyboardViewModel(), target: field)
            view.languageSettings = languages
            view.swipeOverride = true
            XCTAssertTrue(view.readsAllLanguages)
            XCTAssertEqual(view.swipeLanguages, [.english, .spanish])
            XCTAssertEqual(view.plane.spaceLabel, "Multi")
            XCTAssertEqual(view.engine.language, .english)
            XCTAssertEqual(languages.currentKeyboardLanguage, .english)
            XCTAssertEqual(view.engine.partnerLanguage, .spanish)
            XCTAssertEqual(view.plane.swipe?.model.language, "en")
            XCTAssertEqual(view.plane.swipe?.otherModels.map(\.language), ["es"])
            XCTAssertFalse(view.engine.switchesLanguage, "a slide along the space bar switches nothing")
            view.switchLanguage(by: 1)
            XCTAssertEqual(view.engine.language, .english, "there is nothing to switch to")
            XCTAssertEqual(view.plane.spaceLabel, "Multi")
            for word in ["hola", "gracias", "thanks"] { swipe(word, on: view.plane) }
            XCTAssertEqual(field.text, "hola gracias thanks")

            // Swipe typing off: nothing reads several, so the space bar switches as ever.
            view.swipeOverride = false
            XCTAssertFalse(view.readsAllLanguages)
            XCTAssertEqual(view.swipeLanguages, [])
            XCTAssertNil(view.plane.swipe)
            XCTAssertEqual(view.plane.spaceLabel, "English")
            XCTAssertTrue(view.engine.switchesLanguage)
            view.switchLanguage(by: 1)
            XCTAssertEqual(view.engine.language, .spanish)
            XCTAssertEqual(view.plane.spaceLabel, "Español")

            // One language has no other list.
            let alone = FullKeyboardView(model: KeyboardViewModel(), target: FixtureTextTarget())
            alone.swipeOverride = true
            alone.languageOverride = .english
            XCTAssertFalse(alone.readsAllLanguages)
            XCTAssertEqual(alone.plane.swipe?.model.language, "en")
            XCTAssertEqual(alone.plane.swipe?.otherModels.count, 0)
        }
    }

    /// Not only English and Español: every chosen language that swipes is read, however many,
    /// in the order of Settings › Keyboard › Languages. A language that has no swipe, or other
    /// letters, stays a stop of its own on the space bar.
    func testEveryChosenLanguageThatSwipesIsRead() throws {
        try withSharedSettings(["experiments.swipeMoreLanguages": true]) {
            let languages = LanguageSettings(defaults: defaults)
            languages.keyboardLanguages = [.french, .english, .spanish]
            let field = FixtureTextTarget()
            field.autocapitalizationType = UITextAutocapitalizationType.none
            let view = FullKeyboardView(model: KeyboardViewModel(), target: field)
            view.languageSettings = languages
            view.swipeOverride = true
            XCTAssertEqual(view.swipeLanguages, [.french, .english, .spanish])
            XCTAssertEqual(view.plane.spaceLabel, "Multi")
            XCTAssertEqual(view.engine.language, .french, "the first chosen leads, on its own keys")
            XCTAssertEqual(view.plane.swipe?.model.language, "fr")
            XCTAssertEqual(view.plane.swipe?.otherModels.map(\.language), ["en", "es"])
            XCTAssertFalse(view.engine.switchesLanguage)
            for word in ["bonjour", "hello", "gracias"] { swipe(word, on: view.plane) }
            XCTAssertEqual(field.text, "bonjour hello gracias")

            // Polish and French, neither of them English or Español.
            languages.keyboardLanguages = [.polish, .french]
            view.languageSettings = languages
            XCTAssertEqual(view.swipeLanguages, [.polish, .french])
            XCTAssertEqual(view.plane.spaceLabel, "Multi")
            XCTAssertEqual(view.plane.swipe?.otherModels.map(\.language), ["fr"])

            // Русский has other letters and no swipe: the space bar goes between Multi and it.
            languages.keyboardLanguages = [.english, .russian, .spanish]
            view.languageSettings = languages
            XCTAssertEqual(view.swipeLanguages, [.english, .spanish])
            XCTAssertEqual(view.languages.languages, [.english, .russian])
            XCTAssertEqual(view.plane.spaceLabel, "Multi")
            XCTAssertEqual(view.engine.partnerLanguage, .spanish)
            XCTAssertTrue(view.engine.switchesLanguage)
            view.switchLanguage(by: 1)
            XCTAssertEqual(view.engine.language, .russian)
            XCTAssertFalse(view.readsAllLanguages)
            XCTAssertNotEqual(view.plane.spaceLabel, "Multi")
            XCTAssertNil(view.plane.swipe)
            view.switchLanguage(by: 1)
            XCTAssertEqual(view.engine.language, .english)
            XCTAssertEqual(view.plane.spaceLabel, "Multi")
            XCTAssertEqual(view.plane.swipe?.otherModels.map(\.language), ["es"])

            // Swipe typing in more languages off: only English and Español swipe.
            languages.keyboardLanguages = [.english, .spanish, .french]
            view.languageSettings = languages
            XCTAssertEqual(view.swipeLanguages, [.english, .spanish, .french])
            FullKeyboardSettings().swipeMoreLanguages = false
            view.syncLanguage()
            XCTAssertEqual(view.swipeLanguages, [.english, .spanish])
            XCTAssertEqual(view.languages.languages, [.english, .french], "Français is its own stop again")
            XCTAssertEqual(view.plane.spaceLabel, "Multi")

            // One language that swipes beside one that does not: nothing to read together.
            languages.keyboardLanguages = [.english, .russian]
            view.languageSettings = languages
            XCTAssertEqual(view.swipeLanguages, [])
            XCTAssertEqual(view.plane.spaceLabel, "English")
        }
    }
}

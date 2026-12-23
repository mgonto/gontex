import UIKit
import XCTest
@testable import HEX

/// Settings › Labs › Spanish with vos: Español reads its taps and swipes with `es-vos.hextm`,
/// the book model with vos's verb forms and the Río de la Plata's words added
/// (`scripts/build-spanish-vos.py`), and the words it adds are words to autocorrect.
@MainActor
final class SpanishWithVosTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var target: FixtureTextTarget!
    private var engine: FullKeyboardEngine!
    private var now: TimeInterval = 200
    private var runningSystemMajorVersion = 0

    override func setUp() async throws {
        runningSystemMajorVersion = KeyboardLanguage.systemMajorVersion
        KeyboardLanguage.systemMajorVersion = 27
        suiteName = "SpanishWithVosTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        target = FixtureTextTarget()
        target.autocapitalizationType = UITextAutocapitalizationType.none
        let autocorrect = AutocorrectEngine(checker: SystemTextChecker(), learnedWords: LearnedWordsStore(defaults: defaults))
        engine = FullKeyboardEngine(suggestionExecution: .immediate, target: target, autocorrect: autocorrect)
        engine.width = 393
        engine.clock = { [unowned self] in self.now }
        engine.language = .spanish
        engine.configureForField()
    }

    override func tearDown() async throws {
        KeyboardLanguage.systemMajorVersion = runningSystemMajorVersion
        defaults.removePersistentDomain(forName: suiteName)
    }

    /// Gives the keys a bundled Spanish model as the keyboard does with Spatial autocorrect on:
    /// to read taps with, and as the language's words.
    private func read(with name: String) throws {
        let model = try XCTUnwrap(TypingDecoderModel.bundled(name), "\(name).hextm is bundled")
        engine.autocorrect.decoder = TypingDecoder(model: model)
        engine.autocorrect.contextModel = model
    }

    /// What the field holds after `words` are tapped at their keys' centres, a space after each.
    private func typed(_ words: String) -> String {
        while target.hasText { target.deleteBackward() }
        engine.configureForField()
        for word in words.split(separator: " ") {
            for ch in word {
                let key = engine.layout.key(.character(String(ch)))!.frame
                tap(CGPoint(x: key.midX, y: key.midY))
            }
            let space = engine.layout.key(.space)!.frame
            tap(CGPoint(x: space.midX, y: space.midY))
        }
        return target.text.trimmingCharacters(in: .whitespaces)
    }

    private func tap(_ point: CGPoint) {
        engine.touchBegan(id: 1, at: point)
        engine.touchEnded(id: 1, at: point)
        now += 0.3
    }

    private func swipes(with name: String) throws -> (SwipeDecoder, TypingDecoder.Keys) {
        let model = try XCTUnwrap(TypingDecoderModel.bundled(name), "\(name).hextm is bundled")
        var decoder = SwipeDecoder(model: model)
        decoder.neverSuggest = TypingDecoder.NeverSuggest(OffensiveWords.bundled("es").blocked(allowSwearing: false), model: model)
        let keys = try XCTUnwrap(TypingDecoder.Keys(layout: KeyboardLayout(width: 393, language: .spanish)))
        return (decoder, keys)
    }

    private func swiped(_ word: String, _ decoder: SwipeDecoder, _ keys: TypingDecoder.Keys, after previous: String? = nil) -> [String] {
        decoder.decode(SwipePath.through(word, keys: keys), keys: keys, previous: previous).map(\.text)
    }

    // MARK: The switch and the model

    func testOffByDefaultAndOnEspañolReadsWithTheVosModel() throws {
        let settings = FullKeyboardSettings(defaults: defaults)
        XCTAssertFalse(settings.spanishWithVos)
        XCTAssertEqual(settings.typingModel(for: .spanish)?.name, "es")
        settings.spanishWithVos = true
        XCTAssertEqual(defaults.object(forKey: "experiments.spanishWithVos") as? Bool, true)
        let model = try XCTUnwrap(settings.typingModel(for: .spanish))
        XCTAssertEqual(model.name, "es-vos")
        XCTAssertEqual(model.language, "es", "still Spanish: its keys, its partner, its learned words")
        XCTAssertEqual(settings.typingModel(for: .english)?.name, "en", "no other language changes")
    }

    func testTheVosModelIsTheBookModelWithVosAdded() throws {
        let book = try XCTUnwrap(TypingDecoderModel.bundled("es"))
        let vos = try XCTUnwrap(TypingDecoderModel.bundled("es-vos"))
        XCTAssertLessThanOrEqual(vos.byteCount, 3_600_000, "no larger than a language's model may be")
        XCTAssertEqual(vos.wordCount - book.wordCount, 1_594)
        // Every word the books gave Spanish is there at its cost, but the ones that are vos's alone.
        var raised: [String] = []
        for i in 0..<book.wordCount {
            let word = book.word(i)
            let cost = try XCTUnwrap(vos.cost(of: word, after: nil), word)
            if cost != book.cost(of: word, after: nil) { raised.append(word) }
        }
        XCTAssertEqual(
            raised.sorted(),
            ["callate", "cuidate", "decí", "dejate", "fijate", "hacé", "imaginate", "poné", "quedate", "sabé", "sos", "tené", "vení", "vos"]
        )
        func cost(_ word: String) throws -> Double { try XCTUnwrap(vos.cost(of: word, after: nil), word) }
        // A vos form is as common as tú's at most: someone who writes with vos still reads tú.
        for (form, tu) in [("vos", "tú"), ("sos", "eres"), ("tenés", "tienes"), ("querés", "quieres"), ("sabés", "sabes"), ("podés", "puedes")] {
            XCTAssertGreaterThanOrEqual(try cost(form), try cost(tu), form)
            XCTAssertLessThan(try cost(form), try cost(tu) + 1.5, "\(form) is no rare word")
        }
        for form in [
            "mirá", "andá", "pará", "decime", "contame", "dejame", "sentate", "andate", "contámelo", "laburo", "quilombo", "pibe", "bondi",
            "laburar", "bancar", "chau", "jaja", "porfa", "tranqui", "peli",
        ] {
            XCTAssertNil(book.index(of: form), form)
            XCTAssertNotNil(vos.index(of: form), form)
        }
        // What the rule spells and is something else: two words run together, a noun without
        // its accent, a name, a word of another language.
        for other in ["parala", "petalos", "bufalo", "pesame", "alzate"] {
            XCTAssertNil(vos.index(of: other), other)
        }
        // After vos the verb is vos's, and what follows a vos form is what follows tú's.
        XCTAssertTrue(vos.hasPair("vos", "tenés"))
        XCTAssertTrue(vos.hasPair("vos", "sabés"))
        XCTAssertFalse(vos.hasPair("vos", "tenes"))
        XCTAssertFalse(vos.hasPair("vos", "sabes"))
        XCTAssertTrue(vos.hasPair("tenés", "que"))
        XCTAssertTrue(vos.hasPair("tienes", "que"))
        XCTAssertTrue(vos.hasPair("de", "la"))
    }

    func testTheListHoldsEveryWordVosAdds() throws {
        let list = try XCTUnwrap(HexWordList.bundled("es-vos"))
        XCTAssertEqual(list.byteCount, 38_282)
        for word in ["tenés", "decime", "dejame", "pasámelo", "laburo", "bondi", "vos", "sos", "fijate", "chau", "chabón", "bancate", "laburando"] {
            XCTAssertTrue(list.contains(word), word)
        }
        // "pasámelo" is a word and too rare to be read from a slip: on the list, not in the model.
        XCTAssertNil(TypingDecoderModel.bundled("es-vos")?.index(of: "pasámelo"))
        for word in ["casa", "tienes", "tenes", "petalos", "bufalo", "parala"] {
            XCTAssertFalse(list.contains(word), word)
        }
    }

    // MARK: Typing

    func testTypingWritesVosWhereTheBooksWriteTú() throws {
        try read(with: "es")
        XCTAssertEqual(typed("queres"), "quieres")
        XCTAssertEqual(typed("dejame"), "déjame")
        XCTAssertEqual(typed("pasame la sal"), "pásame la sal")

        try read(with: "es-vos")
        // The present, which only lacks its accent, and the imperative with its pronoun, which
        // is not tú's without one.
        XCTAssertEqual(typed("tenes"), "tenés")
        XCTAssertEqual(typed("queres"), "querés")
        XCTAssertEqual(typed("podes"), "podés")
        XCTAssertEqual(typed("si queres"), "si querés")
        XCTAssertEqual(typed("vos tenes que"), "vos tenés que")
        XCTAssertEqual(typed("decime"), "decime")
        XCTAssertEqual(typed("contame"), "contame")
        XCTAssertEqual(typed("dejame"), "dejame")
        XCTAssertEqual(typed("mirame"), "mirame")
        XCTAssertEqual(typed("callate"), "callate")
        XCTAssertEqual(typed("pasame la sal"), "pasame la sal")
        XCTAssertEqual(typed("decimelo"), "decímelo")
        // A slip is read as the vos form.
        XCTAssertEqual(typed("tenws"), "tenés")
        XCTAssertEqual(typed("qyeres"), "querés")
        XCTAssertEqual(typed("decume"), "decime")
        XCTAssertEqual(typed("sentaye"), "sentate")
        // The Río de la Plata's words, and none of them a name.
        XCTAssertEqual(typed("laburar"), "laburar")
        XCTAssertEqual(typed("el bondi"), "el bondi")
        XCTAssertEqual(typed("andate"), "andate")
    }

    func testAWordThatIsAlsoTúsStaysUnlessVosComesBeforeIt() throws {
        try read(with: "es-vos")
        // "sabes" and "mira" are words: nothing says vos was meant.
        XCTAssertEqual(typed("sabes"), "sabes")
        XCTAssertEqual(typed("tu sabes"), "tu sabes")
        XCTAssertEqual(typed("mira"), "mira")
        XCTAssertEqual(typed("tomas"), "tomas")
        XCTAssertEqual(typed("tienes"), "tienes")
        XCTAssertEqual(typed("quieres"), "quieres")
        // After vos the commonest verbs are read as vos's.
        XCTAssertEqual(typed("vos sabes"), "vos sabés")
        XCTAssertEqual(typed("vos tenes"), "vos tenés")
        XCTAssertEqual(typed("vos estas"), "vos estás")
        XCTAssertEqual(typed("vos hablas"), "vos hablas", "a verb the books seldom have after vos stays as typed")
    }

    func testTheRestOfSpanishIsReadAsBefore() throws {
        for name in ["es", "es-vos"] {
            try read(with: name)
            XCTAssertEqual(typed("manana"), "mañana", name)
            XCTAssertEqual(typed("aqui"), "aquí", name)
            XCTAssertEqual(typed("para la"), "para la", name)
            XCTAssertEqual(typed("que haces"), "que haces", name)
            XCTAssertEqual(typed("madrid"), "Madrid", name)
            // A noun without its accent is the noun, though the rule spells a vos form so.
            XCTAssertEqual(typed("petalos"), "pétalos", name)
            XCTAssertEqual(typed("bufalo"), "búfalo", name)
            XCTAssertEqual(typed("pesame"), "pésame", name)
        }
    }

    // MARK: Words

    func testTheWordsVosAddsAreWordsAndTheBooksWordsStayWhatThePhoneSays() throws {
        let checker = engine.autocorrect.checker
        let added = ["tenés", "querés", "mirá", "decime", "dejame", "tranquilizate", "pasámelo", "laburo", "andate", "bondi", "pará"]
        try read(with: "es")
        for word in added { XCTAssertFalse(checker.isWordValid(word), word) }
        XCTAssertEqual(engine.autocorrect.properNoun(for: "andate"), "Andate", "the phone knows it only with a capital")

        try read(with: "es-vos")
        for word in added { XCTAssertTrue(checker.isWordValid(word), word) }
        // The phone's Spanish knows "Andate" and "Bondi": here they are the words, not names.
        XCTAssertNil(engine.autocorrect.properNoun(for: "andate"))
        XCTAssertNil(engine.autocorrect.properNoun(for: "bondi"))
        XCTAssertEqual(engine.autocorrect.properNoun(for: "madrid"), "Madrid", "a name is still one")
        XCTAssertTrue(checker.isWordValid("casa"))
        // A book word is not a word for being in the model: "tenes" is how old books print "tenés".
        XCTAssertNotNil(TypingDecoderModel.bundled("es-vos")?.index(of: "tenes"))
        for word in ["tenes", "petalos", "bufalo", "parala", "qzxjv"] { XCTAssertFalse(checker.isWordValid(word), word) }

        try read(with: "es")
        XCTAssertFalse(checker.isWordValid("tenés"), "the list leaves with the model")
    }

    // MARK: Swipes

    func testSwipesReadVosForms() throws {
        let (book, keys) = try swipes(with: "es")
        let (vos, _) = try swipes(with: "es-vos")
        XCTAssertEqual(swiped("queres", book, keys).first, "quieres")
        XCTAssertEqual(swiped("dejame", book, keys).first, "déjame")
        for (path, word) in [
            ("tenes", "tenés"), ("queres", "querés"), ("podes", "podés"), ("decime", "decime"), ("dejame", "dejame"),
            ("fijate", "fijate"), ("sentate", "sentate"), ("laburo", "laburo"), ("pibe", "pibe"),
        ] {
            XCTAssertEqual(swiped(path, vos, keys).first, word, path)
        }
        // A path tú's word is on reads tú's, and vos's after vos.
        XCTAssertEqual(swiped("tienes", vos, keys).first, "tienes")
        XCTAssertEqual(swiped("quieres", vos, keys).first, "quieres")
        XCTAssertEqual(Array(swiped("sabes", vos, keys).prefix(2)), ["sabes", "sabés"])
        XCTAssertEqual(Array(swiped("sabes", vos, keys, after: "vos").prefix(2)), ["sabés", "sabes"])
        XCTAssertEqual(Array(swiped("mira", vos, keys).prefix(2)), ["mira", "mirá"])
    }

    // MARK: Chat words and the Río de la Plata's own verbs

    func testEverydayChatWordsAreInTheModelWhereTheBooksHaveThemOftenEnough() throws {
        let book = try XCTUnwrap(TypingDecoderModel.bundled("es"))
        let vos = try XCTUnwrap(TypingDecoderModel.bundled("es-vos"))
        let list = try XCTUnwrap(HexWordList.bundled("es-vos"))
        for word in [
            "chau", "jaja", "jajaja", "porfa", "tranqui", "peli", "okey", "genia", "seño", "cafecito", "cortito", "rapidito", "ey", "mmm",
            "sep", "mami", "papi", "viejito", "palta", "coima", "morfi", "ñoquis",
        ] {
            XCTAssertNil(book.index(of: word), word)
            XCTAssertNotNil(vos.index(of: word), word)
            XCTAssertTrue(list.contains(word), word)
        }
        // Their pairs were counted with them: a rebuild from pair counts made before a word
        // joined would leave it without any.
        for (first, second) in [("una", "peli"), ("mi", "mami"), ("mi", "papi"), ("un", "cafecito"), ("el", "viejito")] {
            XCTAssertTrue(vos.hasPair(first, second), "\(first) \(second)")
        }
        // Words the books have too rarely for the model: on the list, so typed they are words.
        for word in ["porfis", "holis", "chabón", "fernet", "ídola", "grosa", "pilcha", "birrita", "mensajito", "chamuyo", "choripán"] {
            XCTAssertNil(vos.index(of: word), word)
            XCTAssertTrue(list.contains(word), word)
        }
    }

    func testAVerbNoDictionaryHasIsConjugatedWhole() throws {
        let vos = try XCTUnwrap(TypingDecoderModel.bundled("es-vos"))
        let list = try XCTUnwrap(HexWordList.bundled("es-vos"))
        // "bancar" and "laburar" are in no Hunspell list, so no rule reached them: only the
        // infinitive "laburar" was a word, listed by hand.
        for form in ["bancar", "laburar"] {
            XCTAssertNotNil(vos.index(of: form), form)
        }
        for form in [
            "bancá", "bancás", "bancate", "bancame", "bancátela", "bancarme", "bancando", "banqué", "laburando", "laburé", "laburás", "laburá",
            "morfando", "garpar", "chamuyando", "boludeando",
        ] {
            XCTAssertTrue(list.contains(form), form)
            XCTAssertNil(vos.index(of: form), "\(form): the books have it too rarely for the model")
        }
        // The books that have these verbs are written with vos, so nothing is raised; and a form
        // they have more often than the infinitive is something else too ("banque" is French's).
        XCTAssertEqual(vos.cost(of: "banque", after: nil), vos.cost(of: "bancar", after: nil))
        // Tú's forms of them are not in the books, and so are no words.
        for other in ["laburas", "báncate", "báncame"] {
            XCTAssertFalse(list.contains(other), other)
        }
    }

    func testChatWordsStayAsTyped() throws {
        try read(with: "es")
        XCTAssertEqual(typed("la seño dijo"), "la señor dijo")
        XCTAssertEqual(typed("bancar"), "banca")
        XCTAssertEqual(typed("porfa avisame"), "porfa avísame")

        try read(with: "es-vos")
        for words in [
            "chau", "nos vemos chau", "jaja dale", "porfa avisame", "tranqui no pasa nada", "una peli", "la seño dijo", "ufa", "ey che",
            "sep dale", "holis", "bancar", "bancame un toque", "que se la banque", "estoy laburando", "un cafecito", "cuenta bancaria",
        ] {
            XCTAssertEqual(typed(words), words)
        }
        // The accent of one the model has is put back.
        XCTAssertEqual(typed("guri"), "gurí")
        XCTAssertEqual(typed("terere"), "tereré")
        // The words a key away from them are theirs still.
        for word in ["pelo", "ser", "sea", "serio", "eh", "señor", "seno", "papa", "pies", "seco", "usa", "cima", "pasta", "el señor", "la ley"] {
            XCTAssertEqual(typed(word), word)
        }
    }

    func testSwipesWriteChatWords() throws {
        let (book, keys) = try swipes(with: "es")
        let (vos, _) = try swipes(with: "es-vos")
        XCTAssertEqual(swiped("chau", book, keys).first, "chat")
        XCTAssertEqual(swiped("peli", book, keys).first, "pelo")
        XCTAssertEqual(swiped("bancar", book, keys).first, "bajar")
        for word in [
            "chau", "jaja", "jajaja", "porfa", "tranqui", "peli", "okey", "seño", "cafecito", "cortito", "rapidito", "ey", "sep", "mami",
            "papi", "viejito", "coima", "morfi", "bancar", "laburar",
        ] {
            XCTAssertEqual(swiped(word, vos, keys).first, word, word)
        }
        // A word on the list alone can be typed, not swiped: a swipe reads the model's words.
        for word in ["holis", "porfis", "bancame", "bancate", "laburando"] {
            XCTAssertFalse(swiped(word, vos, keys).contains(word), word)
        }
        // The paths beside them read as with the book model.
        for word in [
            "pelo", "piel", "ser", "sea", "serio", "eh", "el", "en", "es", "señor", "seno", "chal", "papa", "pies", "seco", "usa", "cima",
            "pasta", "plata", "bonito", "tranquilo",
        ] {
            XCTAssertEqual(swiped(word, vos, keys).first, swiped(word, book, keys).first, word)
        }
        // And after the word the books have before one of them: a scan that lost a letter left
        // "el seño" and "la ey" there, and "la sep" is Mexico's ministry.
        for (previous, word) in [("el", "señor"), ("los", "señores"), ("la", "ley"), ("la", "serie"), ("la", "ser"), ("y", "chal"), ("una", "pelo")] {
            XCTAssertEqual(swiped(word, vos, keys, after: previous).first, swiped(word, book, keys, after: previous).first, "\(previous) \(word)")
        }
        XCTAssertEqual(swiped("señor", vos, keys, after: "el").first, "señor")
        XCTAssertEqual(swiped("ley", vos, keys, after: "la").first, "ley")
    }
}

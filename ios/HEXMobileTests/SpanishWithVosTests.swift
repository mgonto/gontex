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
        XCTAssertEqual(vos.wordCount - book.wordCount, 1_627)
        // Every word the books gave Spanish is there at its cost, but the ones that are vos's
        // alone and the ones the chat list gives a tier.
        var raised: [String] = []
        for i in 0..<book.wordCount {
            let word = book.word(i)
            let cost = try XCTUnwrap(vos.cost(of: word, after: nil), word)
            if cost != book.cost(of: word, after: nil) { raised.append(word) }
        }
        let tiered = [
            "abia", "amia", "avisa", "avía", "birra", "boluda", "boludo", "cea", "conseguí", "copada", "copado", "dale", "garrón",
            "groso", "hez", "hola", "inri", "invertí", "medialunas", "menor", "mesmas", "milanesa", "pese", "revisando", "su", "zarpado",
        ]
        XCTAssertEqual(
            raised.filter { !tiered.contains($0) }.sorted(),
            (Self.irPresents + [
                "callate", "cuidate", "decí", "dejate", "fijate", "hacé", "imaginate", "poné", "quedate", "sabé", "sos", "tené", "vení", "vos",
            ]).sorted()
        )
        XCTAssertEqual(raised.filter(tiered.contains).sorted(), tiered.sorted())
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
        XCTAssertEqual(list.byteCount, 38_665)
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

    // MARK: The -ir verbs

    /// The -ir presents the book model has: vosotros's too, so it had them at the books' cost.
    private static let irPresents = [
        "abrís", "conseguís", "cumplís", "decidís", "decís", "dormís", "escribís", "mentís", "morís", "partís", "pedís", "permitís",
        "preferís", "producís", "recibís", "referís", "regís", "reís", "salís", "seguís", "sentís", "servís", "sufrís", "venís", "vivís",
    ]

    func testAnIrVerbsPresentIsAsCommonAsVossOtherPresents() throws {
        let book = try XCTUnwrap(TypingDecoderModel.bundled("es"))
        let vos = try XCTUnwrap(TypingDecoderModel.bundled("es-vos"))
        let list = try XCTUnwrap(HexWordList.bundled("es-vos"))
        func cost(_ word: String, in model: TypingDecoderModel) throws -> Double { try XCTUnwrap(model.cost(of: word, after: nil), word) }
        for form in Self.irPresents {
            XCTAssertLessThan(try cost(form, in: vos), try cost(form, in: book), form)
            if form == "seguís" { continue } // The chat list's tier is its cost.
            XCTAssertGreaterThanOrEqual(try cost(form, in: vos), try cost(form, in: book) - 3.2 - 0.07, "\(form): no more than the others are raised")
            XCTAssertTrue(list.contains(form), form)
        }
        // As common as tú's at most.
        for (form, tu) in [("venís", "vienes"), ("decís", "dices"), ("salís", "sales"), ("vivís", "vives"), ("sentís", "sientes")] {
            XCTAssertGreaterThanOrEqual(try cost(form, in: vos), try cost(tu, in: vos), form)
            XCTAssertLessThan(try cost(form, in: vos), try cost(tu, in: vos) + 0.2, form)
        }
        // Yo's past, which is spelled as the imperative is, and a city: as the books have them.
        for word in ["salí", "viví", "escribí", "sentí", "parís", "oís"] {
            XCTAssertEqual(try cost(word, in: vos), try cost(word, in: book), word)
        }
        // One the book model lacks has no pairs counted, and stays out.
        for form in ["subís", "elegís", "repetís"] {
            XCTAssertNil(book.index(of: form), form)
            XCTAssertNil(vos.index(of: form), form)
        }
    }

    func testSwipesAndTapsWriteIrPresents() throws {
        let (book, keys) = try swipes(with: "es")
        let (vos, _) = try swipes(with: "es-vos")
        XCTAssertEqual(swiped("salis", book, keys).first, "sales")
        for (path, word) in [("venis", "venís"), ("decis", "decís"), ("salis", "salís"), ("vivis", "vivís"), ("sentis", "sentís"), ("dormis", "dormís")] {
            XCTAssertEqual(swiped(path, vos, keys).first, word, path)
            XCTAssertEqual(swiped(path, vos, keys, after: "vos").first, word, "vos \(path)")
        }
        // The words whose keys are near keep their own swipes.
        for word in ["venía", "vienes", "ven", "veías", "sales", "salía", "salió", "decía", "dices", "vives", "vivía", "sigues", "seguía", "sientes", "sentía", "partes", "París"] {
            XCTAssertEqual(swiped(word.lowercased(), vos, keys).first, swiped(word.lowercased(), book, keys).first, word)
        }
        try read(with: "es-vos")
        for (plain, form) in [("venis", "venís"), ("decis", "decís"), ("salis", "salís"), ("vivis", "vivís")] {
            XCTAssertEqual(typed(plain), form)
            XCTAssertEqual(typed("vos \(plain)"), "vos \(form)")
        }
        for word in ["vienes", "sales", "vives", "sigues", "partes", "seis"] { XCTAssertEqual(typed(word), word) }
    }

    /// "seis" is on the way through its keys and 3.5 nats commoner in the books, so its tier is
    /// what gives "seguís" its swipe.
    func testASwipeOverSeguisWritesItAndSeisKeepsItsOwn() throws {
        let (book, keys) = try swipes(with: "es")
        let (vos, _) = try swipes(with: "es-vos")
        for previous in [nil, "vos", "cómo", "si", "me", "no", "que"] {
            XCTAssertNotEqual(swiped("seguis", book, keys, after: previous).first, "seguís", previous ?? "alone")
            XCTAssertEqual(swiped("seguis", vos, keys, after: previous).first, "seguís", previous ?? "alone")
        }
        let nudges = [CGVector.zero, CGVector(dx: 12, dy: 0), CGVector(dx: -12, dy: 0), CGVector(dx: 0, dy: 14), CGVector(dx: 0, dy: -14)]
        for previous in [nil, "a", "las", "son"] {
            for nudge in nudges {
                let path = SwipePath.through("seis", keys: keys, offset: nudge)
                let read = vos.decode(path, keys: keys, previous: previous).first?.text
                XCTAssertEqual(read, book.decode(path, keys: keys, previous: previous).first?.text, "\(previous ?? "alone") \(nudge)")
                if previous == nil { XCTAssertEqual(read, "seis", "\(nudge)") }
            }
        }
        try read(with: "es-vos")
        XCTAssertEqual(typed("seis"), "seis")
        XCTAssertEqual(typed("seguis"), "seguís")
        XCTAssertEqual(typed("vos seguis"), "vos seguís")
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
        // Words the books have too rarely for the model, and the list gives no tier: on the
        // list, so typed they are words.
        for word in ["chaucito", "ahre", "sánguche", "pochoclo", "matecito", "fotito", "chocotorta", "provoleta"] {
            XCTAssertNil(vos.index(of: word), word)
            XCTAssertTrue(list.contains(word), word)
        }
    }

    func testATierIsWhatAChatWordCostsWhateverTheBooksSay() throws {
        let book = try XCTUnwrap(TypingDecoderModel.bundled("es"))
        let vos = try XCTUnwrap(TypingDecoderModel.bundled("es-vos"))
        let list = try XCTUnwrap(HexWordList.bundled("es-vos"))
        // A word's cost alone is its own and the decoder's 0.92 nats for having no pair.
        func cost(_ word: String, in model: TypingDecoderModel) throws -> Double { try XCTUnwrap(model.cost(of: word, after: nil), word) - 0.92 }
        // scripts/es-vos-chat-words.tsv's tiers, the English chat list's: 10 nats, 12 and 13.5.
        for (tier, words) in [
            // A number is the cost itself: "su" half a nat over "si", an old spelling near the rarest.
            (6.75, ["su"]),
            (16.0, ["avía", "abia", "amia", "hez", "cea", "inri", "mesmas"]),
            (13.0, ["copado"]),
            (10.5, ["avisa", "pese"]),
            (11.5, ["revisando"]),
            (10.0, ["jaja", "jajaja", "chau", "hola", "dale", "seguís", "menor"]),
            (12.0, ["porfa", "tranqui", "finde", "peli", "pibe", "okey", "genia", "laburo", "laburar", "bancar", "boludo", "avisame", "pasame", "mandame", "conseguí", "invertí"]),
            (
                13.5,
                [
                    "holis", "porfis", "chabón", "fernet", "ídola", "grosa", "pilcha", "birrita", "mensajito", "chamuyo", "choripán", "celu",
                    "facu", "quilombo", "pucho", "laburando", "laburé", "bancá", "bancame", "bancate", "garpar", "traeme", "ponele", "birra",
                ]
            ),
        ] {
            for word in words {
                XCTAssertEqual(try cost(word, in: vos), tier, accuracy: 0.001, word)
                XCTAssertTrue(list.contains(word), word)
            }
        }
        // The books have a chat least of all: "jaja" too rarely for their model, "boludo" as
        // a rare word, "hola" rarer than "mirá".
        XCTAssertNil(book.index(of: "jaja"))
        XCTAssertEqual(try cost("boludo", in: book), 14.625, accuracy: 0.001)
        XCTAssertEqual(try cost("hola", in: book), 11.25, accuracy: 0.001)
        // Without a tier a word costs what the books give it: "sep" is September's
        // abbreviation there 641,528 times, and a tier that cost it more gave its swipes to
        // English's "setup" with both languages read.
        XCTAssertEqual(try cost("sep", in: vos), 11.5, accuracy: 0.001)
        XCTAssertEqual(try cost("mami", in: vos), 13.0, accuracy: 0.001)
        XCTAssertEqual(try cost("morfi", in: vos), 15.75, accuracy: 0.001)
        XCTAssertEqual(try cost("gracias", in: vos), try cost("gracias", in: book))
        // After the words the books have before it a tiered word is as much commoner as it is
        // alone, so the pair is kept and tells as much as it did.
        for (first, second) in [("una", "peli"), ("el", "finde"), ("este", "finde"), ("un", "laburo"), ("un", "pibe"), ("la", "facu")] {
            XCTAssertTrue(vos.hasPair(first, second), "\(first) \(second)")
            XCTAssertLessThan(try XCTUnwrap(vos.cost(of: second, after: first)), try cost(second, in: vos), "\(first) \(second)")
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
        for form in ["bancás", "bancátela", "bancarme", "bancando", "banqué", "laburás", "laburá", "morfando", "chamuyando", "boludeando"] {
            XCTAssertTrue(list.contains(form), form)
            XCTAssertNil(vos.index(of: form), "\(form): the books have it too rarely for the model")
        }
        // The chat list's tiers put the everyday ones in the model.
        for form in ["bancá", "bancate", "bancame", "laburando", "laburé", "morfar", "garpar", "chamuyar", "boludear"] {
            XCTAssertTrue(list.contains(form), form)
            XCTAssertNotNil(vos.index(of: form), form)
        }
        // The books that have these verbs are written with vos, so no rule raises one; and a
        // form they have more often than the infinitive is something else too: "banque" is
        // French's, and costs what the books give "bancar" (16.25 nats, and the 0.92 of a word
        // alone), where the tier has "bancar" at 12.
        XCTAssertEqual(try XCTUnwrap(vos.cost(of: "banque", after: nil)), 17.17, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(vos.cost(of: "bancar", after: nil)), 12.92, accuracy: 0.001)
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
        XCTAssertEqual(typed("labure"), "la ubre")

        try read(with: "es-vos")
        for words in [
            "chau", "nos vemos chau", "jaja dale", "porfa avisame", "tranqui no pasa nada", "una peli", "la seño dijo", "ufa", "ey che",
            "sep dale", "holis", "bancar", "bancame un toque", "que se la banque", "estoy laburando", "un cafecito", "cuenta bancaria",
            "hola che", "dale boludo", "este finde", "en el laburo", "mandame la foto", "avisame cuando llegues", "un fernet", "una birra",
        ] {
            XCTAssertEqual(typed(words), words)
        }
        // The accent of one the model has is put back, and a tier puts a word in the model.
        XCTAssertEqual(typed("guri"), "gurí")
        XCTAssertEqual(typed("terere"), "tereré")
        XCTAssertEqual(typed("idola"), "ídola")
        XCTAssertEqual(typed("choripan"), "choripán")
        // "labure" is a word of the list, the subjunctive, so it is not made "laburé".
        XCTAssertEqual(typed("labure"), "labure")
        // And a slip is read as one: a key beside the one meant.
        for (slip, word) in [
            ("jaka", "jaja"), ("finfe", "finde"), ("laburp", "laburo"), ("porfs", "porfa"), ("tranqi", "tranqui"), ("quilonbo", "quilombo"),
            ("birta", "birra"),
        ] {
            XCTAssertEqual(typed(slip), word, slip)
        }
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
        // The ones the books have too rarely for the model are in it by their tier.
        for word in [
            "holis", "porfis", "jeje", "bancame", "bancate", "laburando", "fernet", "birrita", "mensajito", "celu", "facu", "finde", "laburo",
            "boludo", "birra", "quilombo", "pasame", "avisame", "mandame", "hola", "dale",
        ] {
            XCTAssertEqual(swiped(word, vos, keys).first, word, word)
        }
        // A swipe cannot mark an accent: the path over the plain letters writes the word.
        XCTAssertEqual(swiped("chabon", vos, keys).first, "chabón")
        XCTAssertEqual(swiped("choripan", vos, keys).first, "choripán")
        XCTAssertEqual(swiped("laburando", book, keys).first, "labrando")
        XCTAssertEqual(swiped("fernet", book, keys).first, "frente")
        // A word on the list alone can be typed, not swiped: a swipe reads the model's words.
        for word in ["chaucito", "matecito", "bancarme", "bancando"] {
            XCTAssertFalse(swiped(word, vos, keys).contains(word), word)
        }
        // A tiered word a commoner one shares a path with comes second ("poco").
        XCTAssertEqual(Array(swiped("pucho", vos, keys).prefix(3)), ["poco", "pico", "pucho"])
        // "copado" and "copiado" cost about the same: a key's width of path tells them apart.
        XCTAssertEqual(Array(swiped("copado", vos, keys).prefix(2)), ["copado", "copiado"])
        XCTAssertEqual(swiped("copiado", vos, keys).first, "copiado")
        // Everyday words the books' old spellings and rare nouns took the swipe of.
        for word in ["avisa", "había", "vez", "conseguí", "invertí", "revisando", "apuesta", "mejor", "menor", "puede", "pese"] {
            XCTAssertEqual(swiped(word, vos, keys).first, word)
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
        // A tiered word is first after the words that come before it too.
        for (previous, word) in [
            ("una", "peli"), ("la", "peli"), ("el", "finde"), ("este", "finde"), ("un", "laburo"), ("che", "boludo"), ("una", "birra"),
            ("la", "facu"),
        ] {
            XCTAssertEqual(swiped(word, vos, keys, after: previous).first, word, "\(previous) \(word)")
        }
    }

    func testATierTakesNoEnglishWordsSwipeWithEspañolReadBeside() throws {
        // Swipe in all languages on a Duo's cover: English's keys, Español's reading beside
        // them. A tier is checked there too, since a cheaper Spanish word can take the path of
        // the English one next to it: at tier 3 "avisale" took "advisable"'s, and "sep" cost
        // more than the books give it lost its own to "setup"; neither has a tier.
        let english = try XCTUnwrap(TypingDecoderModel.bundled("en"))
        let own = SwipeDecoder(model: english)
        let (vos, _) = try swipes(with: "es-vos")
        let cover = KeyboardLayout(width: 452, language: .english, posture: .cover, windowInset: 7)
        let keys = try XCTUnwrap(TypingDecoder.Keys(layout: cover))
        func mixed(_ word: String, lean: Double) -> String? {
            let path = SwipePath.through(word, keys: keys)
            let beside = vos.decode(path, keys: keys, previous: nil)
            let alone = own.decode(path, keys: keys, previous: nil)
            return SwipeLanguageMix.merge(own: alone, others: [beside], leans: [lean], limit: 3).first?.candidate.text
        }
        // English's words beside the tiered ones, with no word before and after English ones.
        for word in ["advisable", "setup", "stop", "key", "fine", "pine", "genius", "champion", "fact", "comply", "gross", "idols", "haha", "hollis"] {
            for lean in [0.0, -3] {
                XCTAssertEqual(mixed(word, lean: lean), word, "\(word), lean \(lean)")
            }
        }
        // And the tiered ones are written on those keys, with no word before and after Spanish.
        for word in ["jaja", "chau", "dale", "porfa", "tranqui", "peli", "laburo", "boludo", "quilombo", "fernet"] {
            for lean in [0.0, 3] {
                XCTAssertEqual(mixed(word, lean: lean), word, "\(word), lean \(lean)")
            }
        }
        // The two that showed it, after a Spanish word, where Español's reading counts most.
        XCTAssertEqual(mixed("advisable", lean: 3), "advisable")
        XCTAssertEqual(mixed("sep", lean: 3), "sep")
        // One an English word shares its keys with is written once Spanish came before.
        XCTAssertEqual(mixed("birra", lean: 0), "biota")
        XCTAssertEqual(mixed("birra", lean: 3), "birra")
    }
}

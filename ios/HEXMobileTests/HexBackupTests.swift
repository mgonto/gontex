import XCTest
@testable import HEX

/// Settings › Labs › Export and import: the file, what each part carries, and what an import
/// and its undo leave behind.
@MainActor
final class HexBackupTests: XCTestCase {
    private final class MemoryKeys: RemoteTranscriptionKeyStoring, @unchecked Sendable {
        var keys: [RemoteTranscriptionVendor: String] = [:]
        func key(for vendor: RemoteTranscriptionVendor) -> String? { keys[vendor] }
        func setKey(_ key: String?, for vendor: RemoteTranscriptionVendor) throws {
            keys[vendor] = (key?.isEmpty ?? true) ? nil : key
        }
    }

    /// One iPhone's saved settings, files and API keys.
    private struct Phone {
        let defaults: UserDefaults
        let directory: URL
        let keys = MemoryKeys()
        let undoKeys = MemoryKeys()

        @MainActor var store: HexBackupStore { HexBackupStore(defaults: defaults, directory: directory, keys: keys) }
        @MainActor var importer: HexBackupImport {
            HexBackupImport(store: store, undoKeys: undoKeys, undoURL: directory.appendingPathComponent("undo/before.hexbackup"))
        }
        @MainActor var journal: TypingJournalSnapshot { TypingJournal.load(from: directory.appendingPathComponent(TypingJournal.fileName)) }

        func file(_ name: String) -> URL { directory.appendingPathComponent(name) }
    }

    private var phones: [Phone] = []

    private func phone() throws -> Phone {
        let suite = "backup-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let phone = Phone(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)), directory: directory)
        phones.append(phone)
        return phone
    }

    override func tearDown() {
        for phone in phones {
            phone.defaults.removePersistentDomain(forName: phone.directory.lastPathComponent)
            try? FileManager.default.removeItem(at: phone.directory)
        }
        phones = []
        super.tearDown()
    }

    private let clips = [
        ClipboardEntry(text: "copied text", kind: .clip, createdAt: Date(timeIntervalSince1970: 1_790_000_000), pinned: true),
        ClipboardEntry(text: "dictated text", kind: .dictation, createdAt: Date(timeIntervalSince1970: 1_790_000_100)),
    ]

    private func encoded(_ clips: [ClipboardEntry]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return try encoder.encode(clips)
    }

    private func swipeMap() -> SwipeMapModel {
        var plane = SwipeMapModel.Plane(key: 7)
        plane.keys = ["a": SwipeMapKeyStats(n: 40, x: 1.5, y: -2, xx: 3, yy: 4, xy: 0.5)]
        plane.swipes = 31
        plane.gains = [0.1, 0.2]
        return SwipeMapModel(generation: 5, planes: [plane])
    }

    private func journal() -> TypingJournalSnapshot {
        var journal = TypingJournalSnapshot()
        journal.keys = ["a": TypingJournalKeyStats(count: 12, dx: 0.6, dy: -0.4)]
        journal.placeKeys = [TouchLearningPlace.allCases[0].rawValue: ["b": TypingJournalKeyStats(count: 3, dx: 0.1, dy: 0.1)]]
        journal.corrections = [TypingJournalCorrection(kind: .retyped, typed: "caas", final: "casa", at: 1_790_000_000, language: "es")]
        journal.dictationFixes = [TypingJournalDictationFix(kind: .substituted, heard: "jet hub", inserted: "jet hub", meant: "GitHub", count: 2, contradictions: 0, lastAt: 1_790_000_000)]
        journal.dictationOutcomes = [TypingJournalDictationOutcome(outcome: .kept, words: 9, changedWords: 0, at: 1_790_000_000)]
        return journal
    }

    /// Something in every part.
    private func filled() throws -> Phone {
        let phone = try phone()
        let d = phone.defaults
        d.set(false, forKey: "settings.keyboardAutocorrect")
        d.set(0.4, forKey: "settings.keyboardHapticStrength")
        d.set(["en", "es"], forKey: "settings.keyboardLanguages")
        d.set(true, forKey: "experiments.spanishWithVos")
        d.set("casual", forKey: "settings.dictationStyle")
        d.set("Sent from Hex", forKey: "experiments.signatureText")
        d.set(["Taildrive"], forKey: "customVocabulary.terms")
        d.set([["heard": "jet hub", "write": "GitHub"]], forKey: "wordReplacements.entries")
        d.set(try JSONEncoder().encode(["Gontex", "boludo"]), forKey: LearnedWordsStore.defaultsKey)
        d.set(try JSONEncoder().encode(["che": LearnedWordsStore.Pending(sessions: 1, keeps: 1, day: 20_000)]), forKey: LearnedWordsStore.defaultsKey + ".pending")
        d.set(["feedback"], forKey: "typingJournal.disabledDictationFixes")
        d.set(120, forKey: "adaptiveTouch.summary.taps")
        d.set(["😀": [2.0, 1_790_000_000]], forKey: "emoji.usage")
        d.set(["👍": 3], forKey: "emoji.tones")
        d.set(["🧉"], forKey: "emoji.pins")
        d.set(true, forKey: "experiments.clipboardHistory")
        try JSONEncoder().encode(journal()).write(to: phone.file(TypingJournal.fileName))
        try JSONEncoder().encode(["casa": WordUseStore.Use(score: 3.5, day: 20_000, times: 4)]).write(to: phone.file(WordUseStore.fileName))
        try JSONEncoder().encode(swipeMap()).write(to: phone.file(SwipeMap.fileName(for: nil)))
        try AdaptiveTouchModel().serialized().write(to: phone.file(AdaptiveTouch.fileName(for: nil)))
        let clipFolder = phone.directory.appendingPathComponent("Library/Application Support/ClipboardHistory")
        try FileManager.default.createDirectory(at: clipFolder, withIntermediateDirectories: true)
        try encoded(clips).write(to: clipFolder.appendingPathComponent(HexBackup.clipsFile))
        phone.keys.keys[HexBackup.keyHolders[0]] = "sk-abc123"
        return phone
    }

    private func roundTrip(_ backup: HexBackup) throws -> HexBackup {
        try HexBackup.read(backup.data()).get()
    }

    // MARK: Everything

    func testEveryPartReachesAnotherIPhone() throws {
        let from = try filled(), to = try phone()
        let backup = try roundTrip(from.store.current())
        XCTAssertEqual(backup.unreadable, [])
        for part in HexBackup.Part.allCases {
            XCTAssertTrue(backup.has(part), "\(part) has nothing to export")
        }
        XCTAssertEqual(to.importer.run(backup), [])

        for part in HexBackup.Part.allCases where part != .apiKeys {
            for key in part.keys {
                XCTAssertEqual(to.defaults.object(forKey: key) as? NSObject, from.defaults.object(forKey: key) as? NSObject, key)
            }
        }
        XCTAssertEqual(to.journal, journal())
        XCTAssertEqual(WordUseStore.load(from: to.file(WordUseStore.fileName)), ["casa": .init(score: 3.5, day: 20_000, times: 4)])
        let map = try JSONDecoder().decode(SwipeMapModel.self, from: Data(contentsOf: to.file(SwipeMap.fileName(for: nil))))
        XCTAssertEqual(map.planes, swipeMap().planes)
        XCTAssertNotNil(AdaptiveTouchModel(data: try Data(contentsOf: to.file(AdaptiveTouch.fileName(for: nil)))))
        let clipFile = to.directory.appendingPathComponent("Library/Application Support/ClipboardHistory/" + HexBackup.clipsFile)
        XCTAssertEqual(HexBackup.Part.clips(try Data(contentsOf: clipFile)), clips)
        XCTAssertEqual(to.keys.keys, from.keys.keys)
        let learned = try XCTUnwrap(to.defaults.data(forKey: LearnedWordsStore.defaultsKey + ".pending"))
        XCTAssertEqual(try JSONDecoder().decode([String: LearnedWordsStore.Pending].self, from: learned)["che"]?.sessions, 1)
    }

    func testCountsSayWhatIsInTheFile() throws {
        let backup = try filled().store.current()
        XCTAssertEqual(backup.count(of: .dictionary), 2)
        XCTAssertEqual(backup.count(of: .learnedWords), 2)
        XCTAssertEqual(backup.count(of: .wordUses), 1)
        XCTAssertEqual(backup.count(of: .typingCorrections), 1)
        XCTAssertEqual(backup.count(of: .dictationCorrections), 1)
        XCTAssertEqual(backup.count(of: .tapMap), 15)
        XCTAssertEqual(backup.count(of: .swipeMap), 31)
        XCTAssertEqual(backup.count(of: .emoji), 3)
        XCTAssertEqual(backup.count(of: .clipboard), 2)
        XCTAssertEqual(backup.count(of: .apiKeys), 1)
        XCTAssertNil(backup.count(of: .keyboardSettings))
    }

    /// A new iPhone: nothing to export but its settings.
    func testAnIPhoneWithNothingLearnedHasOnlySettings() throws {
        let backup = try phone().store.current()
        XCTAssertEqual(HexBackup.Part.allCases.filter(backup.has), [.keyboardSettings, .dictationSettings])
    }

    // MARK: Choosing

    func testWhatIsLeftOutIsNotInTheFile() throws {
        let from = try filled()
        let data = try from.store.current([.tapMap, .dictionary]).data()
        let backup = try HexBackup.read(data).get()
        XCTAssertEqual(Set(backup.parts.keys), [.tapMap, .dictionary])
        // The journal is one file on the iPhone: only the taps' share of it goes.
        let share = try JSONDecoder().decode(TypingJournalSnapshot.self, from: try XCTUnwrap(backup.parts[.tapMap]?.files[HexBackup.journalFile]))
        XCTAssertEqual(share.keys, journal().keys)
        XCTAssertEqual(share.corrections, [])
        XCTAssertEqual(share.dictationFixes, [])
        for secret in ["caas", "sk-abc123", "copied text", "Gontex"] {
            XCTAssertNil(data.range(of: Data(secret.utf8)), "\(secret) is in the file")
        }
    }

    func testAnImportLeavesTheOtherPartsAlone() throws {
        let from = try filled(), to = try phone()
        to.defaults.set("formal", forKey: "settings.dictationStyle")
        var here = TypingJournalSnapshot()
        here.corrections = [TypingJournalCorrection(kind: .undone, typed: "aca", final: "acá", at: 1_790_000_000)]
        try JSONEncoder().encode(here).write(to: to.file(TypingJournal.fileName))
        to.keys.keys[HexBackup.keyHolders[1]] = "mine"

        let backup = try roundTrip(from.store.current()).keeping([.tapMap, .apiKeys])
        XCTAssertEqual(to.importer.run(backup), [])
        XCTAssertEqual(to.journal.keys, journal().keys)
        XCTAssertEqual(to.journal.corrections, here.corrections)
        XCTAssertEqual(to.defaults.string(forKey: "settings.dictationStyle"), "formal")
        XCTAssertNil(to.defaults.object(forKey: "customVocabulary.terms"))
        XCTAssertEqual(to.keys.keys, [HexBackup.keyHolders[0]: "sk-abc123", HexBackup.keyHolders[1]: "mine"])
    }

    /// A part replaces: what the other iPhone had at its default goes back to it here, and a
    /// setting the file's Hex didn't have yet stays.
    func testADefaultIsImportedAsADefault() throws {
        let from = try phone(), to = try phone()
        to.defaults.set(true, forKey: "experiments.koreanKeyboard")
        to.defaults.set(true, forKey: "experiments.quickAccents")
        var backup = from.store.current([.keyboardSettings])
        backup.parts[.keyboardSettings]?.unset.removeAll { $0 == "experiments.quickAccents" }
        XCTAssertEqual(to.importer.run(try roundTrip(backup)), [])
        XCTAssertNil(to.defaults.object(forKey: "experiments.koreanKeyboard"))
        XCTAssertEqual(to.defaults.bool(forKey: "experiments.quickAccents"), true)
    }

    // MARK: Undo

    func testUndoPutsBackWhatTheImportReplaced() throws {
        let from = try filled(), to = try phone()
        to.defaults.set(["Mine"], forKey: "customVocabulary.terms")
        to.defaults.set(try JSONEncoder().encode(["mío"]), forKey: LearnedWordsStore.defaultsKey)
        to.keys.keys[HexBackup.keyHolders[0]] = "before"
        XCTAssertNil(to.importer.undoDate)

        XCTAssertEqual(to.importer.run(try roundTrip(from.store.current())), [])
        XCTAssertNotNil(to.importer.undoDate)
        let undoFile = to.directory.appendingPathComponent("undo/before.hexbackup")
        XCTAssertNil(try Data(contentsOf: undoFile).range(of: Data("before".utf8)), "keys stay in the Keychain")

        XCTAssertEqual(to.importer.undo(), Set(HexBackup.Part.allCases))
        XCTAssertEqual(to.defaults.stringArray(forKey: "customVocabulary.terms"), ["Mine"])
        XCTAssertEqual(to.defaults.data(forKey: LearnedWordsStore.defaultsKey).flatMap { try? JSONDecoder().decode([String].self, from: $0) }, ["mío"])
        XCTAssertNil(to.defaults.object(forKey: LearnedWordsStore.defaultsKey + ".pending"))
        XCTAssertNil(to.defaults.object(forKey: "settings.keyboardAutocorrect"))
        XCTAssertTrue(to.journal.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: to.file(SwipeMap.fileName(for: nil)).path))
        XCTAssertTrue(WordUseStore.load(from: to.file(WordUseStore.fileName)).isEmpty)
        XCTAssertEqual(to.keys.keys, [HexBackup.keyHolders[0]: "before"])
        XCTAssertNil(to.importer.undo())
        XCTAssertTrue(to.undoKeys.keys.isEmpty)
    }

    func testForgettingTheUndoLeavesNothingBehind() throws {
        let from = try filled(), to = try phone()
        to.keys.keys[HexBackup.keyHolders[0]] = "before"
        _ = to.importer.run(from.store.current())
        to.importer.prune()
        XCTAssertNotNil(to.importer.undoDate, "within the week it stays")
        to.importer.forgetUndo()
        XCTAssertNil(to.importer.undoDate)
        XCTAssertTrue(to.undoKeys.keys.isEmpty)
    }

    // MARK: A keyboard that is still running

    /// A keyboard process outlives the import: it reads what was imported, and its next save
    /// doesn't write what it held over it.
    func testARunningKeyboardTakesTheImport() throws {
        let from = try filled(), to = try phone()
        let words = LearnedWordsStore(defaults: to.defaults)
        words.learn("previa")
        let emoji = EmojiUsageStore(defaults: to.defaults)
        emoji.record("🙃")
        XCTAssertEqual(to.importer.run(try roundTrip(from.store.current())), [])

        // The next time it shows (`FullKeyboardView`).
        LearnedWordsStore.beginSession()
        XCTAssertTrue(words.contains("boludo"))
        XCTAssertFalse(words.contains("previa"))
        words.learn("posta")
        let list = try JSONDecoder().decode([String].self, from: XCTUnwrap(to.defaults.data(forKey: LearnedWordsStore.defaultsKey)))
        XCTAssertEqual(Set(list), ["Gontex", "boludo", "posta"])
        emoji.record("🙃")
        XCTAssertEqual(Set((to.defaults.dictionary(forKey: "emoji.usage") ?? [:]).keys), ["😀", "🙃"])
    }

    /// Reset touch learning ran here after the maps were made: they are the newer thing now.
    func testAnEarlierResetDoesNotEraseTheImportedMaps() throws {
        let from = try filled(), to = try phone()
        AdaptiveTouchSettings(defaults: to.defaults).requestReset()
        let resetAt = AdaptiveTouchSettings(defaults: to.defaults).resetAt
        XCTAssertGreaterThan(resetAt, 5)
        XCTAssertEqual(to.importer.run(try roundTrip(from.store.current([.swipeMap, .tapMap]))), [])
        let map = try JSONDecoder().decode(SwipeMapModel.self, from: Data(contentsOf: to.file(SwipeMap.fileName(for: nil))))
        XCTAssertEqual(map.generation, resetAt)
        XCTAssertEqual(AdaptiveTouchModel(data: try Data(contentsOf: to.file(AdaptiveTouch.fileName(for: nil))))?.generation, resetAt)
    }

    // MARK: Files that aren't right

    func testRefusals() throws {
        func refusal(_ data: Data) -> HexBackup.Refusal? {
            if case .failure(let refusal) = HexBackup.read(data) { refusal } else { nil }
        }
        func file(_ change: (inout [String: Any]) -> Void) throws -> Data {
            var root = try XCTUnwrap(try PropertyListSerialization.propertyList(from: phone().store.current().data(), format: nil) as? [String: Any])
            change(&root)
            return try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
        }
        XCTAssertEqual(refusal(Data()), .notABackup)
        XCTAssertEqual(refusal(Data("{\"format\":\"hex-words\"}".utf8)), .notABackup)
        XCTAssertEqual(refusal(Data("bplist00 cut short".utf8)), .notABackup)
        XCTAssertEqual(refusal(try file { $0["format"] = "another.app" }), .notABackup)
        XCTAssertEqual(refusal(try file { $0["version"] = HexBackup.version + 1 }), .newerVersion)
        XCTAssertEqual(refusal(try file { $0["parts"] = ["fromTheFuture": [String: Any]()] }), .nothingToImport)
        XCTAssertEqual(refusal(Data("bplist00".utf8) + Data(count: HexBackup.maxBytes)), .tooLarge)
    }

    /// Only what a part names is ever saved, whatever the file has.
    func testOnlyKnownSettingsAndFilesAreTaken() throws {
        var backup = HexBackup()
        backup.parts[.keyboardSettings] = .init(
            settings: ["settings.keyboardAutocorrect": false, "experiments.typingLogs": true, "keyboard.command": "x", "settings.dictationStyle": "casual"],
            unset: ["onboarding.completed"], files: ["../escape": Data([1])]
        )
        let read = try roundTrip(backup)
        XCTAssertEqual(read.parts[.keyboardSettings]?.settings.keys.map { $0 }, ["settings.keyboardAutocorrect"])
        XCTAssertEqual(read.parts[.keyboardSettings]?.unset, [])
        XCTAssertEqual(read.parts[.keyboardSettings]?.files.count, 0)
    }

    func testDamagedPartsAreListedAndTheRestIsRead() throws {
        var backup = try filled().store.current([.dictionary, .swipeMap, .learnedWords, .wordUses])
        backup.parts[.swipeMap]?.files[SwipeMap.fileName(for: nil)] = Data("nope".utf8)
        backup.parts[.learnedWords]?.settings[LearnedWordsStore.defaultsKey] = Data("nope".utf8)
        let read = try roundTrip(backup)
        XCTAssertEqual(Set(read.unreadable), [.swipeMap, .learnedWords])
        XCTAssertEqual(Set(read.parts.keys), [.dictionary, .wordUses])
    }

    /// Numbers a keyboard would add up, past what it could.
    func testNumbersAreCutToTheirLimits() throws {
        var backup = HexBackup()
        backup.parts[.wordUses] = .init(files: [
            WordUseStore.fileName: Data(#"{"casa":{"score":1e300,"day":9223372036854775807,"times":9223372036854775807},"no":{"score":-4,"day":-9,"times":-1}}"#.utf8),
        ])
        backup.parts[.learnedWords] = .init(settings: [
            LearnedWordsStore.defaultsKey + ".uses": Data(#"{"casa":{"score":2,"day":9223372036854775807}}"#.utf8),
        ])
        backup.parts[.emoji] = .init(settings: ["emoji.tones": ["👍": 40, "👋": 2], "emoji.usage": ["😀": [1.0], "🙃": [Double.infinity, 1], "🧉": [1.0, 2.0]]])
        backup.parts[.apiKeys] = .init(settings: [HexBackup.keyHolders[0].rawValue: "two\nlines", HexBackup.keyHolders[1].rawValue: " fine "])
        var typed = TypingJournalSnapshot()
        typed.keys = ["a": TypingJournalKeyStats(count: 2, dx: 900, dy: 0), "b": TypingJournalKeyStats(count: 0, dx: 0, dy: 0), "c": TypingJournalKeyStats(count: 4, dx: 1, dy: 1)]
        backup.parts[.tapMap] = .init(files: [HexBackup.journalFile: try JSONEncoder().encode(typed)])
        let read = try roundTrip(backup)

        let uses = try XCTUnwrap(read.parts[.wordUses]?.files[WordUseStore.fileName].flatMap(HexBackup.Part.wordUses))
        XCTAssertLessThan(try XCTUnwrap(uses["casa"]).times, 100_000_000)
        XCTAssertLessThan(try XCTUnwrap(uses["casa"]).day, 10_000_000)
        XCTAssertEqual(uses["no"], .init(score: 0, day: 0, times: 0))
        let learned = try XCTUnwrap(read.parts[.learnedWords]?.settings.values.first as? Data)
        XCTAssertLessThan(try XCTUnwrap(try JSONDecoder().decode([String: LearnedWordsStore.Use].self, from: learned)["casa"]).day, 10_000_000)
        XCTAssertEqual(read.parts[.emoji]?.settings["emoji.tones"] as? [String: Int], ["👋": 2])
        XCTAssertEqual((read.parts[.emoji]?.settings["emoji.usage"] as? [String: [Double]])?.keys.map { $0 }, ["🧉"])
        XCTAssertEqual(read.parts[.apiKeys]?.settings as? [String: String], [HexBackup.keyHolders[1].rawValue: "fine"])
        XCTAssertEqual(read.count(of: .tapMap), 4)
    }

    func testBackupRestoresDeleteSliderAndLeavesMeetingChoicesOnThisPhone() throws {
        let from = try phone()
        let to = try phone()
        let keyboard = FullKeyboardSettings(defaults: to.defaults)
        XCTAssertFalse(keyboard.deleteSlider)
        FullKeyboardSettings(defaults: from.defaults).deleteSlider = true
        let meetings = MeetingSettings(defaults: from.defaults)
        meetings.isEnabled = true
        meetings.keepsAudio = false
        meetings.syncsAudio = true
        MeetingMicrophoneLease.refresh(defaults: from.defaults)
        let backup = try roundTrip(from.store.current())
        XCTAssertEqual(to.importer.run(backup), [])
        XCTAssertTrue(keyboard.deleteSlider)
        let local = MeetingSettings(defaults: to.defaults)
        XCTAssertFalse(local.isEnabled)
        XCTAssertTrue(local.keepsAudio)
        XCTAssertFalse(local.syncsAudio)
        XCTAssertFalse(MeetingMicrophoneLease.isActive(defaults: to.defaults))
    }

    // MARK: What the dictation settings send

    func testTheReviewKnowsWhenDictationWouldLeaveTheIPhone() throws {
        let from = try phone()
        XCTAssertNil(from.store.current().remoteVendor)
        from.defaults.set(true, forKey: RemoteTranscriptionSettings.formerSwitchKey)
        let vendor = try XCTUnwrap(HexBackup.keyHolders.last)
        from.defaults.set(vendor.rawValue, forKey: RemoteTranscriptionSettings.vendorKey)
        XCTAssertEqual(try roundTrip(from.store.current()).remoteVendor, vendor)
        from.defaults.set(false, forKey: RemoteTranscriptionSettings.pickedKey)
        XCTAssertNil(from.store.current().remoteVendor)
    }

    // MARK: Nothing forgotten

    /// "Literally all": reads the sources for the names settings and files are saved under, and
    /// fails on one that no part exports and `HexBackup.notExported` doesn't explain.
    func testEverythingHexSavesIsExportedOrSaysWhyNot() throws {
        let ios = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let prefixes = [
            "experiments", "settings", "keyboard", "emoji", "typingJournal", "adaptiveTouch", "customVocabulary", "meeting", "meetings",
            "wordReplacements", "hexWords", "typingLM", "model", "home", "onboarding", "whatsNew", "reviewPrompt",
            "feedback", "migrations", "import", "cohereNano", "parakeet", "parakeetUltra", "liveDictation", "simulator",
        ]
        // Those, and whatever a line reads or saves by name.
        let name = try NSRegularExpression(
            pattern: "\"((?:\(prefixes.joined(separator: "|")))\\.[A-Za-z0-9_.]+)\"|(?:efaults[^\"\n]*forKey: |AppStorage\\()\"([A-Za-z0-9_.]+)\""
        )
        let exported = Set(HexBackup.Part.allCases.flatMap(\.keys))
        let explained = HexBackup.notExported.flatMap(\.keys)
        // Not Hex's settings: an SF Symbol, a file inside a model, iOS's list of keyboards and
        // a simulator launch argument.
        let other: Set<String> = ["keyboard.chevron.compact.down", "model.mil", "AppleKeyboards", "hexTranslationStatus"]
        var unknown: [String: String] = [:]
        var seen: Set<String> = []
        for folder in ["HEXMobile", "HEXShared", "HEXKeyboard"] {
            let files = try XCTUnwrap(FileManager.default.enumerator(at: ios.appendingPathComponent(folder), includingPropertiesForKeys: nil))
            for case let url as URL in files where url.pathExtension == "swift" && !url.path.contains("/Backup/") {
                let text = try String(contentsOf: url, encoding: .utf8)
                for match in name.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                    let found = Range(match.range(at: 1), in: text) ?? Range(match.range(at: 2), in: text)!
                    let key = String(text[found])
                    seen.insert(key)
                    let known = exported.contains(key) || other.contains(key) || LearnedWordsStore.isScopedKey(key)
                        || explained.contains { $0.hasSuffix(".") ? key.hasPrefix($0) : key == $0 }
                    if !known { unknown[key] = url.lastPathComponent }
                }
            }
        }
        XCTAssertGreaterThan(seen.count, 100, "the sources weren't read")
        XCTAssertEqual(unknown, [:], "add each to a HexBackup.Part, or to HexBackup.notExported with why")
        XCTAssertTrue(exported.isDisjoint(with: explained))
        XCTAssertEqual(exported.count, HexBackup.Part.allCases.reduce(0) { $0 + $1.keys.count }, "a setting is in two parts")
    }

    func testEveryPartIsInOneGroupOnTheScreens() {
        XCTAssertEqual(HexBackup.Part.groups.flatMap(\.parts).map(\.rawValue).sorted(), HexBackup.Part.allCases.map(\.rawValue).sorted())
        for part in HexBackup.Part.allCases {
            XCTAssertFalse(part.title.isEmpty)
            XCTAssertFalse(part.about.isEmpty)
        }
    }

    // MARK: Opening one

    func testAnExportedFileOpensAsABackupAndAWordsFileDoesNot() async throws {
        let phone = try filled()
        let url = try HexBackupPage.temporaryFile(phone.store.current())
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertEqual(url.pathExtension, HexBackup.fileExtension)
        let staged = await HexInbox.stageCoordinated(url, privateFolder: phone.directory.appendingPathComponent("inbox"))
        XCTAssertNil(try XCTUnwrap(staged).result)
        XCTAssertEqual(try HexBackup.read(XCTUnwrap(staged?.backup)).get().parts.count, HexBackup.Part.allCases.count)
        XCTAssertFalse(HexBackup.looksLikeOne(HexWordsWriter.phone(vocabulary: ["Rune"], replacements: [], appVersion: "1").data))
    }
}

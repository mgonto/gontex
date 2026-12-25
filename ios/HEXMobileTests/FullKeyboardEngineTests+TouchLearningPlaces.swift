import UIKit
import XCTest
@testable import HEX

/// Touch learning by screen on a foldable iPhone (`TouchLearningPlace`): each screen's taps
/// are learned apart, always. Swipes read none of it (`FullKeyboardEngine.swipeKeys`); their
/// own map is in `FullKeyboardEngineTests+SwipeMap.swift`.
extension FullKeyboardEngineTests {
    private func learningFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TouchLearningPlaces-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Puts `keys` on one of the Duo's screens (or back on an iPhone's), at that screen's width.
    private func fold(_ keys: FullKeyboardEngine, to posture: KeyboardPosture) {
        keys.performBatchUpdates {
            keys.posture = posture
            switch posture {
            case .phone: (keys.width, keys.windowInset) = (393, 0)
            case .cover: (keys.width, keys.windowInset) = (466, 0)
            case .unfoldedTall: (keys.width, keys.windowInset) = (655, 7)
            case .unfoldedWide: (keys.width, keys.windowInset) = (801, 75)
            }
        }
    }

    /// Admits `taps` labelled taps landing `dx`, `dy` key pitches off each key's drawn centre,
    /// over `sessions` keyboard sessions: enough for a profile to be in use.
    private func land(_ touch: AdaptiveTouch, dx: CGFloat, dy: CGFloat = 0, taps: Int = 240, sessions: Int = 3) throws {
        let geometry = try XCTUnwrap(touch.geometry)
        for n in 0..<taps {
            if n % max(1, taps / sessions) == 0 { touch.beginSession() }
            let slot = n % geometry.letters.count
            let frame = geometry.frames[slot]
            touch.admit(
                slot: slot,
                point: CGPoint(x: frame.midX + dx * geometry.pitch.width, y: frame.midY + dy * geometry.pitch.height),
                quality: AdaptiveTouch.weakQuality
            )
        }
    }

    private func assertSameOffsets(
        _ a: [Character: CGVector], _ b: [Character: CGVector], _ message: String, line: UInt = #line
    ) {
        XCTAssertEqual(a.keys.sorted(), b.keys.sorted(), message, line: line)
        for (letter, offset) in a {
            XCTAssertEqual(b[letter]?.dx ?? .infinity, offset.dx, accuracy: 0.01, "\(message) (\(letter))", line: line)
            XCTAssertEqual(b[letter]?.dy ?? .infinity, offset.dy, accuracy: 0.01, "\(message) (\(letter))", line: line)
        }
    }

    /// A place is the screen the keyboard is on, and only a Duo has one: every other iPhone
    /// keeps its one learning. The keys are in their posture's place, with no switch to ask.
    func testALearningPlaceIsTheDuosScreen() {
        XCTAssertNil(KeyboardPosture.phone.learningPlace, "an iPhone that doesn't fold has one learning")
        XCTAssertEqual(KeyboardPosture.cover.learningPlace, .folded)
        XCTAssertEqual(KeyboardPosture.unfoldedWide.learningPlace, .unfolded)
        XCTAssertEqual(KeyboardPosture.unfoldedTall.learningPlace, .unfolded)
        // The posture is read from the screen the keyboard is on, so there is nothing in between.
        XCTAssertEqual(KeyboardPosture.current(screenSize: CGSize(width: 466, height: 678), isFoldable: true).learningPlace, .folded)
        XCTAssertEqual(KeyboardPosture.current(screenSize: CGSize(width: 678, height: 466), isFoldable: true).learningPlace, .folded)
        XCTAssertEqual(KeyboardPosture.current(screenSize: CGSize(width: 951, height: 669), isFoldable: true).learningPlace, .unfolded)
        XCTAssertEqual(KeyboardPosture.current(screenSize: CGSize(width: 669, height: 951), isFoldable: true).learningPlace, .unfolded)
        XCTAssertNil(KeyboardPosture.current(screenSize: CGSize(width: 951, height: 669), isFoldable: false).learningPlace)

        for posture in [KeyboardPosture.phone, .cover, .unfoldedWide, .unfoldedTall] {
            fold(engine, to: posture)
            XCTAssertEqual(engine.learningPlace, posture.learningPlace)
        }
    }

    /// Learn how I type's tap averages: a tap learned in a place is in that place's averages
    /// and nowhere else, in memory and in the file.
    func testLearnHowITypeKeepsFoldedAndUnfoldedTapsApart() throws {
        let folder = try learningFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = TypingJournalSettings(defaults: defaults)
        let journal = TypingJournal(directory: folder, settings: settings)
        let e = try XCTUnwrap(engine.layout.key(.character("e")))
        let right = CGPoint(x: e.frame.midX + 0.2 * e.frame.width, y: e.frame.midY)
        let left = CGPoint(x: e.frame.midX - 0.2 * e.frame.width, y: e.frame.midY)
        for _ in 0..<30 { journal.recordTap(on: e, at: right, in: .folded) }
        for _ in 0..<40 { journal.recordTap(on: e, at: left, in: .unfolded) }

        XCTAssertEqual(journal.currentKeys(in: .folded)["e"]?.count, 30)
        XCTAssertEqual(journal.currentKeys(in: .folded)["e"]?.meanOffset.dx ?? 0, 0.2, accuracy: 1e-6)
        XCTAssertEqual(journal.currentKeys(in: .unfolded)["e"]?.count, 40)
        XCTAssertEqual(journal.currentKeys(in: .unfolded)["e"]?.meanOffset.dx ?? 0, -0.2, accuracy: 1e-6)
        XCTAssertNil(journal.currentKeys["e"], "the shared averages take no tap learned in a place")
        XCTAssertNil(journal.currentKeys(in: nil)["e"])

        journal.flush()
        let stored = TypingJournal.load(from: folder.appendingPathComponent(TypingJournal.fileName))
        XCTAssertEqual(stored.placeKeys["folded"]?["e"]?.count, 30)
        XCTAssertEqual(stored.placeKeys["unfolded"]?["e"]?.count, 40)
        XCTAssertTrue(stored.keys.isEmpty)
        XCTAssertEqual(stored.tapCount, 70, "Typing insights counts every tap, wherever it was learned")

        // Opened again, each place goes on where it was, and a tap with no place is the shared one.
        let reopened = TypingJournal(directory: folder, settings: settings)
        reopened.recordTap(on: e, at: right, in: .folded)
        reopened.recordTap(on: e, at: left)
        XCTAssertEqual(reopened.current.placeKeys["folded"]?["e"]?.count, 31)
        XCTAssertEqual(reopened.current.placeKeys["unfolded"]?["e"]?.count, 40)
        XCTAssertEqual(reopened.current.keys["e"]?.count, 1)
    }

    /// What was learned before each screen had its own learning is not thrown away: both
    /// places start from it, as at most `inheritedTaps` taps a letter, and each moves to where
    /// its own taps land. Neither reads the other's taps, and the shared averages stay as
    /// they were.
    func testEachPlaceStartsFromWhatWasLearnedBeforeAndItsOwnTapsTakeOver() throws {
        var taps = TypingJournalTaps()
        taps.add(TypingJournalKeyStats(count: 500, dx: 100, dy: -50), to: "e", in: nil)
        taps.add(TypingJournalKeyStats(count: 12, dx: 1.2, dy: 0), to: "q", in: nil)
        let inherited = try XCTUnwrap(taps.keys(in: .folded)["e"])
        XCTAssertEqual(inherited.count, TouchLearningPlace.inheritedTaps)
        XCTAssertEqual(inherited.meanOffset.dx, 0.2, accuracy: 1e-9)
        XCTAssertEqual(inherited.meanOffset.dy, -0.1, accuracy: 1e-9)
        XCTAssertEqual(taps.keys(in: .unfolded)["e"], inherited, "both places start from it")
        XCTAssertEqual(taps.keys(in: .folded)["q"]?.count, 12, "a letter with few taps keeps them all")

        // As many taps of the place's own, landing on the other side, weigh as much.
        let own = TouchLearningPlace.inheritedTaps
        taps.add(TypingJournalKeyStats(count: own, dx: -0.2 * Double(own), dy: 0.1 * Double(own)), to: "e", in: .folded)
        let half = try XCTUnwrap(taps.keys(in: .folded)["e"])
        XCTAssertEqual(half.count, 2 * own)
        XCTAssertEqual(half.meanOffset.dx, 0, accuracy: 1e-9)
        XCTAssertEqual(half.meanOffset.dy, 0, accuracy: 1e-9)
        // Nine times as many more, and the place reads its own landing: (12 - 120) / 660.
        taps.add(TypingJournalKeyStats(count: 9 * own, dx: -0.2 * Double(9 * own), dy: 0), to: "e", in: .folded)
        XCTAssertEqual(try XCTUnwrap(taps.keys(in: .folded)["e"]).meanOffset.dx, -108.0 / 660.0, accuracy: 1e-9)

        XCTAssertEqual(taps.keys(in: .unfolded)["e"], inherited, "the other place read none of it")
        XCTAssertEqual(taps.keys(in: nil)["e"], TypingJournalKeyStats(count: 500, dx: 100, dy: -50), "nor did what was learned before")

        // The decoder's centres follow: folded lands left now, unfolded still right.
        let layout = engine.layout
        XCTAssertLessThan(try XCTUnwrap(TypingDecoder.offsets(from: taps.keys(in: .folded), layout: layout)["e"]).dx, 0)
        XCTAssertGreaterThan(try XCTUnwrap(TypingDecoder.offsets(from: taps.keys(in: .unfolded), layout: layout)["e"]).dx, 0)
        XCTAssertGreaterThan(try XCTUnwrap(TypingDecoder.offsets(from: taps.keys(in: nil), layout: layout)["e"]).dx, 0)
    }

    /// The journal's file gains `placeKeys` only once a place has learned something, and one
    /// written before still loads.
    func testAJournalThatNeverLearnedAPlaceIsWrittenAsBefore() throws {
        var snapshot = TypingJournalSnapshot()
        snapshot.keys["e"] = TypingJournalKeyStats(count: 3, dx: 0.3, dy: 0)
        let plain = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        XCTAssertEqual(Set(plain.keys), ["keys", "corrections", "dictationFixes", "dictationOutcomes"])

        snapshot.placeKeys["folded"] = ["e": TypingJournalKeyStats(count: 1, dx: 0.1, dy: 0)]
        XCTAssertEqual(snapshot.tapCount, 4)
        let data = try JSONEncoder().encode(snapshot)
        XCTAssertEqual(try JSONDecoder().decode(TypingJournalSnapshot.self, from: data), snapshot)

        let old = Data(#"{"keys":{"e":{"count":3,"dx":0.3,"dy":0}},"corrections":[]}"#.utf8)
        let loaded = try JSONDecoder().decode(TypingJournalSnapshot.self, from: old)
        XCTAssertTrue(loaded.placeKeys.isEmpty)
        XCTAssertEqual(loaded.keys["e"]?.count, 3)
    }

    /// The keys hand each tap to the place they are in: an iPhone's go to the shared averages,
    /// a Duo's to its screen's own.
    func testATapTeachesOnlyTheScreenItLandedOn() throws {
        let folder = try learningFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let journal = TypingJournal(directory: folder, settings: TypingJournalSettings(defaults: defaults))
        engine.journal = journal
        type("hello ")
        XCTAssertEqual(journal.current.keys["l"]?.count, 2, "an iPhone that doesn't fold: the shared averages")
        XCTAssertTrue(journal.current.placeKeys.isEmpty)

        fold(engine, to: .cover)
        type("hello ")
        XCTAssertEqual(journal.current.placeKeys["folded"]?["l"]?.count, 2)
        XCTAssertNil(journal.current.placeKeys["unfolded"])
        fold(engine, to: .unfoldedTall)
        type("hello hello ")
        XCTAssertEqual(journal.current.placeKeys["unfolded"]?["l"]?.count, 4)
        XCTAssertEqual(journal.current.placeKeys["folded"]?["l"]?.count, 2, "unfolded taps never reach the folded averages")
        XCTAssertEqual(journal.current.keys["l"]?.count, 2, "what was learned before stays as it was")
        fold(engine, to: .cover)
        type("hello ")
        XCTAssertEqual(journal.current.placeKeys["folded"]?["l"]?.count, 4, "folded again: the cover screen's own")
        XCTAssertEqual(journal.current.placeKeys["unfolded"]?["l"]?.count, 4)
    }

    /// Adaptive touch: each place has its own file. Both start as the shared file was, so the
    /// profile learned on a screen goes on there, and what one screen learns afterwards
    /// changes neither the other's file nor the shared one. A reset drops them all.
    func testAdaptiveTouchKeepsAFileForEachPlaceAndBothStartFromTheSharedOne() throws {
        let folder = try learningFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = AdaptiveTouchSettings(defaults: defaults)
        XCTAssertEqual(AdaptiveTouch.fileName(for: nil), AdaptiveTouch.fileName, "no place: the file it always had")
        XCTAssertEqual(AdaptiveTouch.defaultURL(for: nil), AdaptiveTouch.defaultURL)
        let sharedURL = folder.appendingPathComponent(AdaptiveTouch.fileName(for: nil))
        let foldedURL = folder.appendingPathComponent(AdaptiveTouch.fileName(for: .folded))
        let unfoldedURL = folder.appendingPathComponent(AdaptiveTouch.fileName(for: .unfolded))
        XCTAssertEqual(Set([sharedURL, foldedURL, unfoldedURL]).count, 3)
        XCTAssertEqual(
            AdaptiveTouch.defaultURL(for: .folded)?.deletingLastPathComponent(), AdaptiveTouch.defaultURL?.deletingLastPathComponent()
        )

        // Before each screen had its own: one file, taught on the cover screen by thumbs that land right.
        fold(engine, to: .cover)
        let before = AdaptiveTouch(storage: .file(sharedURL), settings: settings)
        engine.adaptiveTouch = before
        try land(before, dx: 0.2)
        XCTAssertTrue(before.isActive)
        let learnedFolded = before.offsets(for: engine.layout)
        XCTAssertGreaterThan(try XCTUnwrap(learnedFolded["e"]).dx, 0)
        before.save()
        AdaptiveTouch.waitForWrites()
        let sharedData = try Data(contentsOf: sharedURL)

        // Folded goes on from it, and has its own file from its first save.
        let folded = AdaptiveTouch(storage: .file(foldedURL), settings: settings, place: .folded, inheriting: sharedURL)
        engine.adaptiveTouch = folded
        assertSameOffsets(folded.offsets(for: engine.layout), learnedFolded, "nothing learned is thrown away")
        XCTAssertFalse(FileManager.default.fileExists(atPath: foldedURL.path))
        folded.save()
        AdaptiveTouch.waitForWrites()
        XCTAssertEqual(try Data(contentsOf: foldedURL).count, AdaptiveTouchModel.byteCount)

        // Unfolded starts from the same file, which holds nothing for its key plane, and
        // learns its own: thumbs that land left.
        fold(engine, to: .unfoldedTall)
        let unfolded = AdaptiveTouch(storage: .file(unfoldedURL), settings: settings, place: .unfolded, inheriting: sharedURL)
        engine.adaptiveTouch = unfolded
        XCTAssertTrue(unfolded.offsets(for: engine.layout).isEmpty, "no profile for this screen yet")
        try land(unfolded, dx: -0.2)
        XCTAssertTrue(unfolded.isActive)
        let learnedUnfolded = unfolded.offsets(for: engine.layout)
        XCTAssertLessThan(try XCTUnwrap(learnedUnfolded["e"]).dx, 0)
        unfolded.save()
        AdaptiveTouch.waitForWrites()

        // Each file holds its own screen's learning; the shared one is as it was.
        XCTAssertEqual(try Data(contentsOf: sharedURL), sharedData, "the shared file is left as it was")
        let foldedAgain = AdaptiveTouch(storage: .file(foldedURL), settings: settings, place: .folded, inheriting: sharedURL)
        XCTAssertTrue(foldedAgain.offsets(for: engine.layout).isEmpty, "the folded file never learned the inner screen")
        fold(engine, to: .cover)
        engine.adaptiveTouch = foldedAgain
        assertSameOffsets(foldedAgain.offsets(for: engine.layout), learnedFolded, "unfolded taps never reach the folded file")
        fold(engine, to: .unfoldedTall)
        let unfoldedAgain = AdaptiveTouch(storage: .file(unfoldedURL), settings: settings, place: .unfolded, inheriting: sharedURL)
        engine.adaptiveTouch = unfoldedAgain
        assertSameOffsets(unfoldedAgain.offsets(for: engine.layout), learnedUnfolded, "the inner screen's own file")

        // Reset touch learning: a place's file from before it is dropped, and the shared
        // file from before it is not inherited again.
        settings.requestReset()
        unfoldedAgain.applyResetIfNeeded()
        XCTAssertFalse(FileManager.default.fileExists(atPath: unfoldedURL.path))
        let foldedAfterReset = AdaptiveTouch(storage: .file(foldedURL), settings: settings, place: .folded, inheriting: sharedURL)
        XCTAssertTrue(foldedAfterReset.model.contexts.allSatisfy { $0.geometry == 0 })
        XCTAssertFalse(FileManager.default.fileExists(atPath: foldedURL.path))
        let neverSaved = AdaptiveTouch(storage: .file(unfoldedURL), settings: settings, place: .unfolded, inheriting: sharedURL)
        XCTAssertTrue(neverSaved.model.contexts.allSatisfy { $0.geometry == 0 }, "a reset is never undone by the shared file")
    }

    /// Without Full Access the averages live in memory only: each place still has its own,
    /// kept while the keyboard is on the other screen.
    func testWithoutFullAccessEachPlaceKeepsItsOwnAveragesInMemory() {
        let settings = AdaptiveTouchSettings(defaults: defaults)
        let learning = TypingJournalSettings(defaults: defaults)
        learning.isEnabled = false
        XCTAssertNil(AdaptiveTouch.sharedIfEnabled(settings: settings, persistent: false))
        learning.isEnabled = true
        defer {
            learning.isEnabled = false
            _ = AdaptiveTouch.sharedIfEnabled(settings: settings, persistent: false)
        }
        let shared = AdaptiveTouch.sharedIfEnabled(settings: settings, persistent: false)
        XCTAssertEqual(shared?.storage, .memory)
        XCTAssertNil(shared?.place)
        XCTAssertTrue(AdaptiveTouch.sharedIfEnabled(settings: settings, persistent: false) === shared, "no place: the one it always had")

        let folded = AdaptiveTouch.sharedIfEnabled(settings: settings, persistent: false, place: .folded)
        XCTAssertEqual(folded?.place, .folded)
        XCTAssertFalse(folded === shared)
        let unfolded = AdaptiveTouch.sharedIfEnabled(settings: settings, persistent: false, place: .unfolded)
        XCTAssertEqual(unfolded?.place, .unfolded)
        XCTAssertFalse(unfolded === folded)
        XCTAssertTrue(
            AdaptiveTouch.sharedIfEnabled(settings: settings, persistent: false, place: .folded) === folded,
            "folded again: the cover screen's averages, as they were"
        )
        XCTAssertTrue(AdaptiveTouch.sharedIfEnabled(settings: settings, persistent: false, place: .unfolded) === unfolded)
        XCTAssertTrue(AdaptiveTouch.current === unfolded)
    }

    /// A swipe is read against the keys as drawn, whatever taps taught: not Learn how I
    /// type's offsets, and not Adaptive touch's centres once a profile is in use. Taps and
    /// swipes each learn from their own kind of touch.
    func testSwipeTypingNeverReadsWhatTapsLearned() throws {
        let (field, plane) = try swipeKeyboard()
        let keys = plane.engine
        let stock = keys.swipeKeys
        XCTAssertEqual(stock, TypingDecoder.Keys(layout: keys.layout))

        // Learn how I type's offsets: this thumb lands low on the top row.
        var offsets: [Character: CGVector] = [:]
        for letter in "qwertyuiop" { offsets[letter] = CGVector(dx: 0, dy: 0.35 * stock.pitch.height) }
        keys.tapOffsets = offsets
        let learned = try XCTUnwrap(TypingDecoder.Keys(layout: keys.layout, offsets: offsets))
        XCTAssertEqual(keys.autocorrect.decoderKeys, learned, "the tap decoder reads them")
        XCTAssertEqual(keys.swipeKeys, stock, "Swipe typing reads the drawn keys")
        keys.tapOffsets = [:]

        // Adaptive touch, with a profile in use.
        let touch = AdaptiveTouch(storage: .memory, settings: AdaptiveTouchSettings(defaults: defaults))
        keys.adaptiveTouch = touch
        try land(touch, dx: 0.2, dy: 0.15)
        XCTAssertTrue(touch.isActive)
        XCTAssertNotEqual(try XCTUnwrap(keys.autocorrect.decoderKeys), stock, "the tap decoder reads its centres")
        XCTAssertEqual(keys.swipeKeys, stock, "and a swipe still reads the drawn keys")
        XCTAssertNil(keys.swipeMapProfile, "taps teach the swipe map nothing")

        swipe("hello", on: plane)
        XCTAssertEqual(field.text, "hello")
    }

    /// The bundled table of where swipes pass each key is for QWERTY as drawn: three level
    /// rows. Keys moved off their rows are not that.
    func testTheBundledSwipeTableIsForQwertyAsDrawn() throws {
        let (_, plane) = try swipeKeyboard()
        let stock = plane.engine.swipeKeys
        XCTAssertTrue(SwipeDecoder.isStandardQwerty(stock))
        var tilted: [Character: CGVector] = [:]
        tilted["p"] = CGVector(dx: 0, dy: 0.4 * stock.pitch.height)
        XCTAssertFalse(SwipeDecoder.isStandardQwerty(try XCTUnwrap(TypingDecoder.Keys(layout: plane.engine.layout, offsets: tilted))))
    }
}

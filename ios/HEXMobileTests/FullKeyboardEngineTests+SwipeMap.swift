import UIKit
import XCTest
@testable import HEX

/// The swipe map (`SwipeMap`): where your swipes pass each key and how widely, learned from
/// swipes only and read by swipes only, one for each screen of a foldable iPhone.
extension FullKeyboardEngineTests {
    /// A swipe keyboard where Learn how I type may learn, with an empty swipe map in memory.
    private func learningSwipeKeyboard(_ text: String = "") throws -> (FixtureTextTarget, KeyboardKeyPlaneView, SwipeMap) {
        let (field, plane) = try swipeKeyboard(text)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SwipeMap-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        plane.engine.journal = TypingJournal(directory: folder, settings: TypingJournalSettings(defaults: defaults))
        let map = SwipeMap(storage: .memory, settings: AdaptiveTouchSettings(defaults: defaults))
        plane.engine.swipeMap = map
        return (field, plane, map)
    }

    /// A swipe through `word`'s keys, moved by `dx`, `dy` key pitches, read as `readings`.
    private func trace(
        _ word: String, keys: TypingDecoder.Keys, dx: CGFloat = 0, dy: CGFloat = 0, readings: [String]? = nil, plane: UInt64 = 7
    ) -> SwipeMapTrace {
        let offset = CGVector(dx: dx * keys.pitch.width, dy: dy * keys.pitch.height)
        return SwipeMapTrace(
            path: SwipePath.through(word, keys: keys, offset: offset), times: nil, keys: keys, plane: plane,
            candidates: Set(readings ?? [word])
        )
    }

    /// Ends a swipe on `plane` that read as `readings`, the path being `through`'s.
    private func swipe(_ readings: [String], through word: String, on plane: KeyboardKeyPlaneView) {
        let keys = plane.engine.swipeKeys
        let key = plane.engine.layout.key(.character(String(word.prefix(1))))!
        plane.engine.touchBegan(id: 93, at: CGPoint(x: key.frame.midX, y: key.frame.midY))
        plane.engine.beginSwipe(touchID: 93)
        let path = SwipePath.through(word, keys: keys)
        plane.engine.endSwipe(
            typing: readings, points: path.count, decodeTime: 0.001,
            trace: plane.engine.swipeMapTrace(path: path, times: [], keys: keys, readings: readings)
        )
    }

    // MARK: - The map

    /// A key moves toward where swipes pass it, a little after a few swipes and most of the
    /// way after many, never past its bound. Its size takes far more swipes to change, and
    /// stays within its range.
    func testAKeyMovesTowardWhereSwipesPassItAndItsSizeFollowsSlowly() {
        let prior = SwipeDecoder.KeyGaussian(muX: 0.05, muY: -0.02, sigmaX: 0.29, sigmaY: 0.26, rho: 0)
        XCTAssertEqual(SwipeMapModel.gaussian(prior: prior, stats: nil), prior, "nothing learned: the key as it was")
        XCTAssertEqual(SwipeMapModel.gaussian(prior: prior, stats: SwipeMapKeyStats()), prior)

        func learned(_ count: Int, dx: Double, dy: Double, spread: Double = 0) -> SwipeDecoder.KeyGaussian {
            var stats = SwipeMapKeyStats()
            for n in 0..<count {
                // Alternating about the mean, `spread` either side.
                let side = n % 2 == 0 ? spread : -spread
                stats.add(SwipeMapObservation(key: "e", dx: dx + side, dy: dy + side, weight: 1, kind: .start))
            }
            return SwipeMapModel.gaussian(prior: prior, stats: stats)
        }

        let few = learned(2, dx: 0.25, dy: 0.18)
        XCTAssertEqual(few.muX, 0.05 + (0.25 - 0.05) * 2 / 12, accuracy: 1e-9, "two swipes: a sixth of the way")
        XCTAssertEqual(few.muY, -0.02 + (0.18 + 0.02) * 2 / 12, accuracy: 1e-9)
        let many = learned(200, dx: 0.25, dy: 0.18)
        XCTAssertEqual(many.muX, 0.05 + (0.25 - 0.05) * 200 / 210, accuracy: 1e-9)
        XCTAssertGreaterThan(many.muX, 0.23)

        let far = learned(200, dx: 0.9, dy: -0.9)
        XCTAssertEqual(far.muX, 0.05 + SwipeMapModel.maxShiftX, accuracy: 1e-9, "never past its bound")
        XCTAssertEqual(far.muY, -0.02 - SwipeMapModel.maxShiftY, accuracy: 1e-9)

        // Size: ten tight swipes barely change it, hundreds do, down to its floor.
        let tightFew = learned(10, dx: 0.1, dy: 0.1)
        XCTAssertEqual(tightFew.sigmaX, 0.29 * (40.0 / 50.0).squareRoot(), accuracy: 1e-9)
        XCTAssertGreaterThan(tightFew.sigmaX, 0.29 * 0.89)
        let tightMany = learned(300, dx: 0.1, dy: 0.1)
        XCTAssertEqual(tightMany.sigmaX, 0.29 * SwipeMapModel.spreadRange.lowerBound, accuracy: 1e-9)
        XCTAssertEqual(tightMany.sigmaY, 0.26 * SwipeMapModel.spreadRange.lowerBound, accuracy: 1e-9)
        // Swipes that scatter as widely as the key already is leave it its size, however many.
        XCTAssertEqual(learned(300, dx: 0.1, dy: 0, spread: 0.29).sigmaX, 0.29, accuracy: 1e-9)
        // Wide swipes make it bigger, up to its ceiling.
        let wide = learned(300, dx: 0, dy: 0, spread: 0.6)
        XCTAssertEqual(wide.sigmaX, 0.29 * SwipeMapModel.spreadRange.upperBound, accuracy: 1e-9)
        let some = learned(40, dx: 0, dy: 0, spread: 0.4)
        XCTAssertEqual(some.sigmaX, ((40 * 0.29 * 0.29 + 40 * 0.16) / 80).squareRoot(), accuracy: 1e-6)
        XCTAssertLessThan(some.sigmaX, 0.29 * SwipeMapModel.spreadRange.upperBound)
        XCTAssertGreaterThan(some.rho, 0, "x and y moving together lean the key")
        XCTAssertLessThanOrEqual(some.rho, SwipeMapModel.maxRho)

        // Old swipes fade once a key has plenty.
        var stats = SwipeMapKeyStats()
        for _ in 0..<1000 { stats.add(SwipeMapObservation(key: "e", dx: 0.2, dy: 0, weight: 1, kind: .end)) }
        XCTAssertEqual(stats.n, SwipeMapModel.keyWeightLimit, accuracy: 1e-6)
        XCTAssertEqual(stats.x / stats.n, 0.2, accuracy: 1e-9)
    }

    /// A plane is read only once it has learned enough, and only while its swipes read better
    /// with it; at most `planeLimit` planes are kept, the one unused longest giving way.
    func testAPlaneIsReadOnlyOnceItLearnedEnoughAndWhileItHelps() throws {
        var model = SwipeMapModel()
        let touch = [
            SwipeMapObservation(key: "h", dx: 0.2, dy: 0.1, weight: 1, kind: .start),
            SwipeMapObservation(key: "o", dx: 0.2, dy: 0.1, weight: 1, kind: .end),
        ]
        XCTAssertNil(model.learn([], plane: 1, priors: [:], now: 1), "a swipe with no touch to learn from")
        XCTAssertTrue(model.planes.isEmpty)
        var learned = 0
        while Double(2 * learned) < SwipeMapModel.activeWeight - 2 {
            model.learn(touch, plane: 1, priors: [:], now: Double(learned))
            learned += 1
        }
        XCTAssertNil(model.profile(for: 1), "not enough yet: swipes read as without a map")
        let gain = model.learn(touch, plane: 1, priors: [:], now: 100)
        XCTAssertGreaterThan(try XCTUnwrap(gain), 0, "the map explained this swipe better than the keys as they were")
        let profile = try XCTUnwrap(model.profile(for: 1))
        XCTAssertEqual(profile.keys.keys.sorted(), ["h", "o"])
        XCTAssertNil(model.profile(for: 2), "another plane learned nothing")
        XCTAssertGreaterThan(profile.gaussian(for: "h", prior: nil).muX, 0.1)
        XCTAssertEqual(profile.gaussian(for: "z", prior: nil), SwipeMapModel.neutral, "a key no swipe taught is as it was")

        // Swipes that read worse with the map switch it off for the plane; it goes on learning.
        model.planes[0].gains = Array(repeating: -0.2, count: SwipeMapModel.monitorWindow)
        let against = touch.map { SwipeMapObservation(key: $0.key, dx: -0.5, dy: -0.4, weight: 1, kind: $0.kind) }
        XCTAssertLessThan(try XCTUnwrap(model.learn(against, plane: 1, priors: [:], now: 101)), 0)
        XCTAssertFalse(model.planes[0].engaged)
        XCTAssertNil(model.profile(for: 1))
        model.planes[0].gains = Array(repeating: 0.2, count: SwipeMapModel.monitorWindow)
        model.learn(touch, plane: 1, priors: [:], now: 102)
        XCTAssertTrue(model.planes[0].engaged, "and back on once they read better again")
        XCTAssertNotNil(model.profile(for: 1))

        // Taking a swipe back leaves what was there before it.
        var before = model
        before.planes[0].gains = []
        let extra = [SwipeMapObservation(key: "q", dx: 0.3, dy: 0, weight: 2, kind: .start)]
        model.learn(extra, plane: 1, priors: [:], now: 103)
        XCTAssertNotNil(model.planes[0].keys["q"])
        model.unlearn(extra, plane: 1)
        XCTAssertEqual(model.planes[0].keys["q"], SwipeMapKeyStats())
        XCTAssertEqual(model.planes[0].swipes, before.planes[0].swipes)

        for plane in 2...UInt64(SwipeMapModel.planeLimit + 1) {
            model.learn(touch, plane: plane, priors: [:], now: 200 + Double(plane))
        }
        XCTAssertEqual(model.planes.count, SwipeMapModel.planeLimit)
        XCTAssertFalse(model.planes.contains { $0.key == 1 }, "the plane unused longest gave way")
    }

    // MARK: - What a swipe teaches

    /// A swipe teaches where it went down for its word's first key, where it lifted for the
    /// last, and where it turned for each key between that the word turns sharply at. A key
    /// the path only runs through teaches nothing, and neither does a touch far off its key.
    func testASwipeTeachesItsEndsAndItsCorners() throws {
        let (_, plane) = try swipeKeyboard()
        let keys = plane.engine.swipeKeys

        let hello = trace("hello", keys: keys, dx: 0.2, dy: -0.1).observations(for: "hello")
        XCTAssertEqual(hello.map(\.key), ["h", "e", "l", "o"], "a double letter is one key")
        XCTAssertEqual(hello.map(\.kind), [.start, .corner, .corner, .end])
        for touch in hello {
            XCTAssertEqual(touch.dx, 0.2, accuracy: 0.03, "\(touch.key)")
            XCTAssertEqual(touch.dy, -0.1, accuracy: 0.03, "\(touch.key)")
        }
        XCTAssertEqual(hello.map(\.weight), [1, 0.5, 0.5, 1], "a corner counts for half")

        // P, O, W, E, R: the path runs straight through O and E, and turns back at W.
        let power = trace("power", keys: keys).observations(for: "power", weight: 2)
        XCTAssertEqual(power.map(\.key), ["p", "w", "r"])
        XCTAssertEqual(power.map(\.weight), [2, 1, 2], "how sure the word is weighs every touch")
        for touch in power {
            XCTAssertEqual(touch.dx, 0, accuracy: 0.03)
            XCTAssertEqual(touch.dy, 0, accuracy: 0.03)
        }

        // A touch far off its key counts for less, and past the gate for nothing.
        let off = trace("hello", keys: keys, dx: 0.9).observations(for: "hello")
        XCTAssertEqual(off.map(\.kind), [.start, .end], "0.9 of a pitch is past a corner's gate")
        XCTAssertEqual(off.first?.weight ?? 0, SwipeMapTrace.endsTaper / 0.9, accuracy: 0.01)
        let near = trace("hello", keys: keys, dx: 0.7).observations(for: "hello")
        XCTAssertEqual(near.map(\.kind), [.start, .corner, .corner, .end])
        XCTAssertEqual(near[1].weight, SwipeMapTrace.cornerWeight * SwipeMapTrace.cornerTaper / 0.7, accuracy: 0.01)
        XCTAssertTrue(trace("hello", keys: keys, dx: 1.2).observations(for: "hello").isEmpty)

        // The path's turns are its own: where it changes direction, not where it is nearest a key.
        let line = [(0.0, 0.0), (1, 0), (2, 0), (3, 0), (3, 1), (3, 2), (1.5, 2), (0, 2)].map { SwipeDecoder.Vec(x: $0.0, y: $0.1) }
        XCTAssertEqual(SwipeMapTrace.turns(in: line), [3, 5])
        XCTAssertEqual(SwipeMapTrace.turns(in: Array(line.prefix(4))), [], "a straight line turns nowhere")
        let wobble = [(0.0, 0.0), (1, 0.05), (2, -0.05), (3, 0)].map { SwipeDecoder.Vec(x: $0.0, y: $0.1) }
        XCTAssertEqual(SwipeMapTrace.turns(in: wobble), [], "and a wobble is no turn")

        // Letters with no key of their own, and words that are one key or not on these keys.
        XCTAssertEqual(trace("café", keys: keys).sequence(of: "café"), ["c", "a", "f", "e"])
        XCTAssertEqual(trace("i'm", keys: keys).sequence(of: "I'm"), ["i", "m"])
        XCTAssertNil(trace("aa", keys: keys).sequence(of: "aa"))
        XCTAssertNil(trace("a1", keys: keys).sequence(of: "a1"))
        XCTAssertTrue(trace("hello", keys: keys).observations(for: "a1").isEmpty)
    }

    /// A thumb already moving fast when it touched down, or still moving fast when it
    /// lifted, was not on its key there: the decoder reads that end where the thumb was
    /// heading, and the map learns nothing from it.
    func testAFastLaunchOrLiftIsNoTouchOnItsKey() throws {
        let (_, plane) = try swipeKeyboard()
        let keys = plane.engine.swipeKeys
        let path = SwipePath.through("hello", keys: keys)
        func times(fast: Range<Int>) -> [TimeInterval] {
            var out: [TimeInterval] = [0]
            for index in 1..<path.count { out.append(out[index - 1] + (fast.contains(index) ? 0.0008 : 0.008)) }
            return out
        }
        func kinds(_ times: [TimeInterval]) -> [SwipeMapObservation.Kind] {
            SwipeMapTrace(path: path, times: times, keys: keys, plane: 7, candidates: ["hello"])
                .observations(for: "hello").map(\.kind)
        }
        XCTAssertEqual(kinds(times(fast: 0..<0)), [.start, .corner, .corner, .end], "an even pace: both ends count")
        XCTAssertEqual(kinds(times(fast: 0..<6)), [.corner, .corner, .end], "a fast launch")
        XCTAssertEqual(kinds(times(fast: (path.count - 6)..<path.count)), [.start, .corner, .corner], "a fast lift")
    }

    // MARK: - Which word a swipe meant

    /// A swiped word is one its swipe meant once the next word is finished right after it,
    /// with it still in place: by another swipe, by taps, or by taps autocorrect changed. A
    /// space or a mark after it shows nothing yet, and a word that was edited did not stand.
    func testASwipedWordStoodOnceTheNextWordIsFinishedAfterIt() {
        func lesson(after text: String) -> SwipeLessons.Lesson {
            SwipeLessons.Lesson(
                traces: [], word: "hello", quality: .stood,
                tail: String(text.suffix(SwipeLessons.tailLength)), whole: text.count <= SwipeLessons.tailLength
            )
        }
        let staged = lesson(after: "oh hello")
        func stands(_ before: String, _ token: String?, _ ending: SwipeLessons.Ending) -> Bool? {
            SwipeLessons.stands(staged, in: before, token: token, ending: ending)
        }
        XCTAssertEqual(stands("oh hello", "hello", .swipe), true, "the next swipe goes in right after it")
        XCTAssertEqual(stands("oh hello ", nil, .swipe), true, "after a space")
        XCTAssertEqual(stands("oh hello, ", nil, .swipe), true, "after a comma")
        XCTAssertEqual(stands("oh hello big", "big", .swipe), true, "after a tapped word")
        XCTAssertEqual(stands("oh hello big", "big", .typed), true, "the tapped word after it ends")
        XCTAssertEqual(stands("oh hello. big", "big", .typed), true)
        XCTAssertEqual(stands("oh hello ", nil, .corrected), true, "the word after it was autocorrected")

        XCTAssertNil(stands("oh hello", "hello", .typed), "a space after the swiped word itself: nothing yet")
        XCTAssertNil(stands("oh hello.", nil, .typed), "a mark, then a space: nothing yet")
        XCTAssertNil(stands("oh hello. ", nil, .typed))

        XCTAssertEqual(stands("oh hell", "hell", .typed), false, "a letter was deleted")
        XCTAssertEqual(stands("oh hell", "hell", .swipe), false)
        XCTAssertEqual(stands("oh hello's", "hello's", .typed), false, "it became another word")
        XCTAssertEqual(stands("oh help big", "big", .typed), false)
        XCTAssertEqual(stands("oh hello", nil, .corrected), false, "nothing between them")
        XCTAssertEqual(stands("oh hello ... big", "big", .typed), false, "too much between them")
        XCTAssertEqual(stands("so oh hello big", "big", .typed), false, "the text before it changed")

        // The message sent with it in place: nothing will follow its last word.
        XCTAssertEqual(stands("oh hello", "hello", .sent), true, "the last word of the message")
        XCTAssertEqual(stands("oh hello?", nil, .sent), true)
        XCTAssertEqual(stands("oh hello big", "big", .sent), true, "a tapped word after it, never finished")
        XCTAssertEqual(stands("oh hell", "hell", .sent), false)
        XCTAssertEqual(stands("oh", "oh", .sent), false, "it was taken out before the message went")

        // Made into another word by hand where it went in: the swipe meant that word.
        XCTAssertEqual(SwipeLessons.rewritten(staged, as: "help", in: "oh help")?.word, "help")
        XCTAssertEqual(SwipeLessons.rewritten(staged, as: "help", in: "oh help")?.rejected, ["hello"])
        XCTAssertEqual(SwipeLessons.rewritten(staged, as: "help", in: "oh help")?.quality, .retried)
        XCTAssertNil(SwipeLessons.rewritten(staged, as: "hellos", in: "oh hellos"), "letters added: the swipe did type it")
        XCTAssertNil(SwipeLessons.rewritten(staged, as: "help", in: "so oh help"), "somewhere else")
        XCTAssertNil(SwipeLessons.rewritten(staged, as: "big", in: "oh hello big"))

        // Long text is known by its end.
        let long = lesson(after: String(repeating: "word ", count: 20) + "hello")
        XCTAssertFalse(long.whole)
        XCTAssertEqual(
            SwipeLessons.stands(long, in: String(repeating: "word ", count: 20) + "hello big", token: "big", ending: .typed), true
        )
    }

    /// The whole of it on the keys: a swipe teaches nothing until the next word shows its
    /// word stood.
    func testASwipeIsLearnedOnceItsWordStood() throws {
        let (field, plane, map) = try learningSwipeKeyboard()
        swipe("hello", on: plane)
        XCTAssertEqual(field.text, "hello")
        XCTAssertEqual(plane.engine.swipeRetries.lessons.staged?.word, "hello")
        XCTAssertTrue(map.model.planes.isEmpty, "nothing shows yet that it stood")

        tap(.space, on: plane)
        XCTAssertTrue(map.model.planes.isEmpty, "a space after it shows nothing")
        XCTAssertNotNil(plane.engine.swipeRetries.lessons.staged)

        swipe("world", on: plane)
        XCTAssertEqual(field.text, "hello world")
        let learned = try XCTUnwrap(map.model.planes.first)
        XCTAssertEqual(learned.swipes, 1)
        XCTAssertEqual(learned.key, SwipeMap.plane(of: plane.engine.layout))
        XCTAssertEqual(learned.keys.keys.sorted(), ["e", "h", "l", "o"])
        XCTAssertEqual(learned.keys["h"]?.n, 1)
        XCTAssertEqual(learned.keys["e"]?.n, 0.5)
        XCTAssertEqual(plane.engine.swipeRetries.lessons.staged?.word, "world", "the last word waits for the next")

        // A tapped word after it shows it too.
        for letter in "big" { tap(.character(String(letter)), on: plane) }
        XCTAssertEqual(map.model.planes.first?.swipes, 1, "the tapped word is not finished yet")
        tap(.space, on: plane)
        XCTAssertEqual(field.text, "hello world big ")
        XCTAssertEqual(map.model.planes.first?.swipes, 2)
        XCTAssertNotNil(map.model.planes.first?.keys["w"])
        XCTAssertNil(plane.engine.swipeRetries.lessons.staged)
        XCTAssertNil(plane.engine.swipeMapProfile, "two swipes are far from enough to read the map")
    }

    /// The last word of a message has no word after it to show it stood: the message being
    /// sent with it in place does, when the app empties its field. A reading picked in the
    /// strip, a swipe made again and a word tapped in right before sending are learned too.
    func testAMessageSentWithTheSwipedWordInPlaceShowsItStood() throws {
        var (field, plane, map) = try learningSwipeKeyboard()
        swipe("hello", on: plane)
        XCTAssertTrue(map.model.planes.isEmpty)
        field.send()
        plane.engine.textDidChange()
        XCTAssertEqual(map.model.planes.first?.swipes, 1)
        XCTAssertEqual(map.model.planes.first?.keys["h"]?.n, 1)
        XCTAssertNil(plane.engine.swipeRetries.lessons.staged)

        // Deleting in the next message takes nothing back from the one that went.
        swipe("hello", on: plane)
        tap(.delete, on: plane)
        XCTAssertEqual(field.text, "")
        XCTAssertEqual(map.model.planes.first?.swipes, 1)
        swipe("world", on: plane)
        field.send()
        plane.engine.textDidChange()
        XCTAssertEqual(map.model.planes.first?.swipes, 2, "only the word that went: the one taken back was never read as it")
        XCTAssertEqual(map.model.planes.first?.keys["h"]?.n, 1)

        // An app that swaps its field for an empty one instead.
        (field, plane, map) = try learningSwipeKeyboard()
        swipe("hello", on: plane)
        tap(.space, on: plane)
        field.send()
        plane.engine.configureForField()
        XCTAssertEqual(map.model.planes.first?.swipes, 1)

        // A reading picked in the strip, then sent.
        (field, plane, map) = try learningSwipeKeyboard("so")
        swipe(["two", "yep", "tip"], through: "yep", on: plane)
        plane.engine.acceptSuggestion(try XCTUnwrap(plane.engine.suggestions.first { $0.replacement == "yep" }))
        field.send()
        plane.engine.textDidChange()
        XCTAssertEqual(map.model.planes.first?.swipes, 1)
        XCTAssertEqual(map.model.planes.first?.keys["y"]?.n, 2)

        // Taken back and swiped again, then sent.
        (field, plane, map) = try learningSwipeKeyboard("so")
        swipe(["two", "yep", "tip"], through: "yep", on: plane)
        tap(.delete, on: plane)
        swipe(["two", "yep", "tip"], through: "yep", on: plane)
        XCTAssertEqual(field.text, "so yep")
        field.send()
        plane.engine.textDidChange()
        XCTAssertEqual(map.model.planes.first?.swipes, 2)
        XCTAssertEqual(map.model.planes.first?.keys["y"]?.n, 2.5)

        // Taken back and tapped in, then sent with no space after it.
        (field, plane, map) = try learningSwipeKeyboard("so")
        swipe(["the", "they", "then"], through: "they", on: plane)
        tap(.delete, on: plane)
        tap(.space, on: plane)
        for letter in "they" { tap(.character(String(letter)), on: plane) }
        XCTAssertTrue(map.model.planes.isEmpty)
        field.send()
        plane.engine.textDidChange()
        XCTAssertEqual(map.model.planes.first?.swipes, 1)
        XCTAssertEqual(map.model.planes.first?.keys["y"]?.n, 1.5)

        // The cursor moved, or the word was taken out before the message went: nothing.
        (field, plane, map) = try learningSwipeKeyboard("so")
        swipe("hello", on: plane)
        field.adjustTextPosition(byCharacterOffset: -3)
        plane.engine.textDidChange()
        XCTAssertTrue(map.model.planes.isEmpty)
        field.send()
        plane.engine.textDidChange()
        XCTAssertTrue(map.model.planes.isEmpty, "the keys no longer know what the text was")
        (field, plane, map) = try learningSwipeKeyboard("so")
        swipe("hello", on: plane)
        tap(.delete, on: plane)
        field.send()
        plane.engine.textDidChange()
        XCTAssertTrue(map.model.planes.isEmpty)
    }

    /// Delete takes a swiped word back: its swipe did not mean it. The swipe meant the word
    /// that goes in there next and stands, if it was read as that word among others: the
    /// next swipe's, or one tapped in. Anything else, and the swipe teaches the map nothing.
    func testASwipeTakenBackMeantTheWordThatReplacedIt() throws {
        // Swiped again there: both swipes meant the word that stood.
        var (field, plane, map) = try learningSwipeKeyboard("so")
        swipe(["two", "yep", "tip"], through: "yep", on: plane)
        XCTAssertEqual(field.text, "so two")
        tap(.delete, on: plane)
        XCTAssertNil(plane.engine.swipeRetries.lessons.staged)
        swipe(["two", "yep", "tip"], through: "yep", on: plane)
        XCTAssertEqual(field.text, "so yep", "the next reading")
        XCTAssertEqual(plane.engine.swipeRetries.lessons.staged?.traces.count, 2)
        XCTAssertTrue(map.model.planes.isEmpty)
        swipe("world", on: plane)
        XCTAssertEqual(map.model.planes.first?.swipes, 2, "the swipe that typed it and the one taken back")
        XCTAssertEqual(map.model.planes.first?.keys["y"]?.n, 2.5, "stood counts 1, a swipe taken back and retried 1.5")
        XCTAssertNil(map.model.planes.first?.keys["t"], "never as the word that was taken back")

        // Tapped in there instead.
        (field, plane, map) = try learningSwipeKeyboard("so")
        swipe(["the", "they", "then"], through: "they", on: plane)
        tap(.delete, on: plane)
        XCTAssertEqual(field.text, "so")
        tap(.space, on: plane)
        for letter in "they" { tap(.character(String(letter)), on: plane) }
        XCTAssertTrue(map.model.planes.isEmpty)
        tap(.space, on: plane)
        XCTAssertEqual(field.text, "so they ")
        XCTAssertEqual(map.model.planes.first?.swipes, 1)
        XCTAssertEqual(map.model.planes.first?.keys["y"]?.n, 1.5)

        // A word its path was never read as, or nothing at all: no lesson.
        (field, plane, map) = try learningSwipeKeyboard("so")
        swipe(["the", "they", "then"], through: "they", on: plane)
        tap(.delete, on: plane)
        tap(.space, on: plane)
        for letter in "what" { tap(.character(String(letter)), on: plane) }
        tap(.space, on: plane)
        XCTAssertEqual(field.text, "so what ")
        XCTAssertTrue(map.model.planes.isEmpty)
        swipe(["the", "they"], through: "they", on: plane)
        tap(.delete, on: plane)
        swipe(["hello"], through: "hello", on: plane)
        swipe(["world"], through: "world", on: plane)
        XCTAssertEqual(map.model.planes.first?.swipes, 1, "only the swipe whose word stood")
        XCTAssertNil(map.model.planes.first?.keys["t"])
    }

    /// Another reading picked in the strip is the word the swipe meant, once it stands, and
    /// counts for more than a word that was only left alone.
    func testAReadingPickedInTheStripIsTheWordTheSwipeMeant() throws {
        let (field, plane, map) = try learningSwipeKeyboard("so")
        swipe(["two", "yep", "tip"], through: "yep", on: plane)
        let pick = try XCTUnwrap(plane.engine.suggestions.first { $0.replacement == "yep" })
        plane.engine.acceptSuggestion(pick)
        XCTAssertEqual(field.text, "so yep")
        XCTAssertEqual(plane.engine.swipeRetries.lessons.staged?.word, "yep")
        XCTAssertEqual(plane.engine.swipeRetries.lessons.staged?.quality, .picked)
        XCTAssertTrue(map.model.planes.isEmpty)
        swipe(["world"], through: "world", on: plane)
        XCTAssertEqual(map.model.planes.first?.swipes, 1)
        XCTAssertEqual(map.model.planes.first?.keys["y"]?.n, 2)
        XCTAssertEqual(map.model.planes.first?.keys["p"]?.n, 2)

        // Smart context autocorrect rewriting the word after all takes the lesson back.
        swipe(["hello"], through: "hello", on: plane)
        XCTAssertEqual(map.model.planes.first?.swipes, 2)
        XCTAssertNotNil(map.model.planes.first?.keys["w"])
        plane.engine.swipeLessonRewritten("World")
        XCTAssertEqual(map.model.planes.first?.swipes, 1)
        XCTAssertEqual(map.model.planes.first?.keys["w"], SwipeMapKeyStats())
        XCTAssertEqual(map.model.planes.first?.keys["y"]?.n, 2, "only that one")
    }

    /// A swipe put right counts for the word it meant and against the word it typed
    /// (`WordUseStore.noteCorrection`), however it was put right: another reading picked in
    /// the strip, the swipe taken back and made again, or the word tapped in there instead.
    func testASwipePutRightCountsForTheWordMeantAndAgainstTheOneTyped() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("WordUse-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let english = try XCTUnwrap(TypingDecoderModel.bundled("en"))
        func keyboard() throws -> (FixtureTextTarget, KeyboardKeyPlaneView, WordUseStore) {
            let (field, plane, _) = try learningSwipeKeyboard("so")
            let store = WordUseStore(directory: folder, settings: TypingJournalSettings(defaults: defaults))
            plane.engine.setWordUse(store, models: [english])
            return (field, plane, store)
        }
        func counts(_ store: WordUseStore) -> [String: [Double]] {
            store.uses.filter { $0.value.fixed != nil || $0.value.rejected != nil }.mapValues { [$0.fixed ?? 0, $0.rejected ?? 0] }
        }

        // Picked in the strip.
        var (field, plane, store) = try keyboard()
        swipe(["two", "yep", "tip"], through: "yep", on: plane)
        plane.engine.acceptSuggestion(try XCTUnwrap(plane.engine.suggestions.first { $0.replacement == "yep" }))
        XCTAssertEqual(counts(store), [:], "until the word stands")
        swipe(["world"], through: "world", on: plane)
        XCTAssertEqual(field.text, "so yep world")
        XCTAssertEqual(counts(store), ["yep": [1, 0], "two": [0, 1]])
        XCTAssertNotNil(plane.engine.autocorrect.wordLeans?.uses["two"]?.rejected, "the next swipe reads with it")

        // Taken back and swiped again.
        (field, plane, store) = try keyboard()
        swipe(["two", "yep", "tip"], through: "yep", on: plane)
        tap(.delete, on: plane)
        swipe(["two", "yep", "tip"], through: "yep", on: plane)
        XCTAssertEqual(field.text, "so yep")
        swipe(["world"], through: "world", on: plane)
        XCTAssertEqual(counts(store), ["yep": [1, 0], "two": [0, 1]])

        // Tapped in there instead.
        (field, plane, store) = try keyboard()
        swipe(["the", "they", "then"], through: "they", on: plane)
        tap(.delete, on: plane)
        tap(.space, on: plane)
        for letter in "they" { tap(.character(String(letter)), on: plane) }
        tap(.space, on: plane)
        XCTAssertEqual(field.text, "so they ")
        XCTAssertEqual(counts(store), ["they": [1, 0], "the": [0, 1]])

        // A word tapped in that the swipe was never read as: nothing for the map, and counted.
        (field, plane, store) = try keyboard()
        swipe(["the", "they", "then"], through: "they", on: plane)
        tap(.delete, on: plane)
        tap(.space, on: plane)
        for letter in "what" { tap(.character(String(letter)), on: plane) }
        tap(.space, on: plane)
        XCTAssertEqual(field.text, "so what ")
        XCTAssertEqual(counts(store), ["what": [1, 0], "the": [0, 1]])
        XCTAssertTrue(try XCTUnwrap(plane.engine.swipeMap).model.planes.isEmpty)

        // Made into another word by hand: its last letters deleted and tapped again.
        (field, plane, store) = try keyboard()
        swipe(["tip", "top", "to"], through: "top", on: plane)
        tap(.character("q"), on: plane)
        while field.text != "so t" { tap(.delete, on: plane) }
        for letter in "op" { tap(.character(String(letter)), on: plane) }
        XCTAssertEqual(counts(store), [:], "until the word ends")
        tap(.space, on: plane)
        XCTAssertEqual(field.text, "so top ")
        XCTAssertEqual(counts(store), ["top": [1, 0], "tip": [0, 1]])
        XCTAssertEqual(try XCTUnwrap(plane.engine.swipeMap).model.planes.first?.keys["p"]?.n, 1.5, "the swipe had read it too")

        // Put right, then sent.
        (field, plane, store) = try keyboard()
        swipe(["two", "yep", "tip"], through: "yep", on: plane)
        plane.engine.acceptSuggestion(try XCTUnwrap(plane.engine.suggestions.first { $0.replacement == "yep" }))
        field.send()
        plane.engine.textDidChange()
        XCTAssertEqual(counts(store), ["yep": [1, 0], "two": [0, 1]])

        // A swipe that stood as it was read counts neither way, and nothing does without the list.
        (field, plane, store) = try keyboard()
        swipe(["two", "yep"], through: "two", on: plane)
        swipe(["world"], through: "world", on: plane)
        XCTAssertEqual(counts(store), [:])
        plane.engine.setWordUse(nil, models: [])
        swipe(["two", "yep", "tip"], through: "yep", on: plane)
        plane.engine.acceptSuggestion(try XCTUnwrap(plane.engine.suggestions.first { $0.replacement == "yep" }))
        swipe(["world"], through: "world", on: plane)
        XCTAssertEqual(counts(store), [:])
    }

    /// A word that stood because the next one was swiped, then deleted with it: its swipe did
    /// not mean it, so the map takes back what it learned from it, once delete reaches the
    /// word and not before.
    func testAWordDeletedRightAfterTheNextOneIsUnlearned() throws {
        let (field, plane, map) = try learningSwipeKeyboard()
        swipe("hello", on: plane)
        swipe("world", on: plane)
        let kept = try XCTUnwrap(map.model.planes.first)
        XCTAssertEqual(kept.swipes, 1)
        swipe("there", on: plane)
        XCTAssertEqual(field.text, "hello world there")
        XCTAssertEqual(map.model.planes.first?.swipes, 2)
        XCTAssertEqual(map.model.planes.first?.keys["w"]?.n, 1)

        tap(.delete, on: plane)
        XCTAssertEqual(field.text, "hello world", "the whole swiped word")
        XCTAssertEqual(map.model.planes.first?.swipes, 2, "\"world\" is still there")
        XCTAssertEqual(plane.engine.swipeRetries.lessons.lastTaught?.lesson.word, "world")

        tap(.delete, on: plane)
        XCTAssertEqual(field.text, "hello worl")
        XCTAssertNil(plane.engine.swipeRetries.lessons.lastTaught)
        let left = try XCTUnwrap(map.model.planes.first)
        XCTAssertEqual(left.swipes, 1)
        XCTAssertEqual(left.gains, kept.gains)
        XCTAssertEqual(left.keys["w"], SwipeMapKeyStats())
        for key in ["h", "e", "l", "o"] {
            XCTAssertEqual(left.keys[key]?.n ?? 0, kept.keys[key]?.n ?? 0, accuracy: 1e-9, key)
            XCTAssertEqual(left.keys[key]?.x ?? 0, kept.keys[key]?.x ?? 0, accuracy: 1e-9, key)
        }

        // Deleting on, into words from before it, takes nothing more back.
        for _ in 0..<8 { tap(.delete, on: plane) }
        XCTAssertEqual(field.text, "he")
        XCTAssertEqual(map.model.planes.first?.swipes, 1)
    }

    /// The word that goes in where the unlearned one was is the one both swipes meant, if the
    /// first was read as it among others: swiped, or the word edited into it.
    func testTheWordThatReplacesAnUnlearnedOneIsLearnedInItsPlace() throws {
        // Swiped again.
        var (field, plane, map) = try learningSwipeKeyboard("so")
        swipe(["two", "yep", "tip"], through: "yep", on: plane)
        swipe("hello", on: plane)
        XCTAssertNotNil(map.model.planes.first?.keys["t"], "learned as the word it typed")
        tap(.delete, on: plane)
        for _ in 0..<3 { tap(.delete, on: plane) }
        XCTAssertEqual(field.text, "so ")
        XCTAssertEqual(map.model.planes.first?.swipes, 0)
        swipe("yep", on: plane)
        XCTAssertEqual(field.text, "so yep")
        XCTAssertEqual(plane.engine.swipeRetries.lessons.staged?.traces.count, 2)
        swipe("world", on: plane)
        XCTAssertEqual(map.model.planes.first?.swipes, 2)
        XCTAssertEqual(map.model.planes.first?.keys["y"]?.n, 2.5, "the swipe that stood, and the one taken back")
        XCTAssertEqual(map.model.planes.first?.keys["t"], SwipeMapKeyStats())

        // Both go again if that word is deleted too.
        tap(.delete, on: plane)
        tap(.delete, on: plane)
        XCTAssertEqual(field.text, "so ye")
        XCTAssertEqual(map.model.planes.first?.swipes, 0)
        XCTAssertEqual(map.model.planes.first?.keys["y"]?.n ?? 0, 0, accuracy: 1e-9)

        // Its end deleted and typed again.
        (field, plane, map) = try learningSwipeKeyboard("so")
        swipe(["then", "they"], through: "they", on: plane)
        swipe("hello", on: plane)
        tap(.delete, on: plane)
        tap(.delete, on: plane)
        XCTAssertEqual(field.text, "so the")
        XCTAssertEqual(map.model.planes.first?.swipes, 0)
        tap(.character("y"), on: plane)
        tap(.space, on: plane)
        XCTAssertEqual(field.text, "so they ")
        XCTAssertEqual(map.model.planes.first?.swipes, 1)
        XCTAssertEqual(map.model.planes.first?.keys["y"]?.n, 1.5)
        XCTAssertEqual(map.model.planes.first?.keys["n"]?.n ?? 0, 0, "nothing as the word it typed")
        // A tapped word that taught a swipe is taken back the same way.
        tap(.delete, on: plane)
        XCTAssertEqual(map.model.planes.first?.swipes, 1, "the space after it")
        tap(.delete, on: plane)
        XCTAssertEqual(field.text, "so the")
        XCTAssertEqual(map.model.planes.first?.swipes, 0)
    }

    /// However it goes: letter by letter, by a held delete's whole words, by a slide on the
    /// delete key or by a pick in the strip; and moving away from the text ends it, as for a
    /// word not yet learned.
    func testEveryDeleteThatReachesTheWordUnlearnsIt() throws {
        func taught() throws -> (FixtureTextTarget, KeyboardKeyPlaneView, SwipeMap) {
            let (field, plane, map) = try learningSwipeKeyboard("so")
            swipe("hello", on: plane)
            swipe("world", on: plane)
            XCTAssertEqual(field.text, "so hello world")
            XCTAssertEqual(map.model.planes.first?.swipes, 1)
            return (field, plane, map)
        }
        var (field, plane, map) = try taught()
        plane.engine.deleteWordBackward()
        XCTAssertEqual(map.model.planes.first?.swipes, 1)
        plane.engine.deleteWordBackward()
        XCTAssertEqual(field.text, "so ")
        XCTAssertEqual(map.model.planes.first?.swipes, 0)

        (field, plane, map) = try taught()
        for _ in 0..<6 { plane.engine.deleteBackward(takesSwipeBack: false, source: "repeat") }
        XCTAssertEqual(field.text, "so hello")
        XCTAssertEqual(map.model.planes.first?.swipes, 1)
        plane.engine.deleteBackward(takesSwipeBack: false, source: "repeat")
        XCTAssertEqual(map.model.planes.first?.swipes, 0)

        // The slide on delete, a word a step.
        (field, plane, map) = try taught()
        let slide = DeleteWordSwipe(engine: plane.engine, touchID: 1, startX: 0)
        let step = max(1, plane.engine.layout.letterWidth)
        slide.move(to: -step * 1.1)
        XCTAssertEqual(field.text, "so hello ")
        XCTAssertEqual(map.model.planes.first?.swipes, 1)
        slide.move(to: -step * 2.1)
        XCTAssertEqual(field.text, "so ")
        XCTAssertEqual(map.model.planes.first?.swipes, 0)
        slide.finish()

        // A word picked in the strip over it, once the one after it is gone.
        (field, plane, map) = try taught()
        for _ in 0..<6 { plane.engine.deleteBackward(takesSwipeBack: false) }
        XCTAssertEqual(field.text, "so hello")
        plane.engine.acceptSuggestion(KeyboardSuggestion(displayText: "hell", replacement: "hell", kind: .secondary))
        XCTAssertTrue(field.text.hasPrefix("so hell "), field.text)
        XCTAssertEqual(map.model.planes.first?.swipes, 0)

        (field, plane, map) = try taught()
        plane.engine.forgetTextAroundKeys()
        for _ in 0..<8 { plane.engine.deleteBackward(takesSwipeBack: false) }
        XCTAssertEqual(field.text, "so hel")
        XCTAssertEqual(map.model.planes.first?.swipes, 1, "the cursor had moved: the word is not followed any more")
    }

    /// Where a learned word ends in the text, and what a delete reaches.
    func testADeleteReachesTheLearnedWordOnlyWhereItWentIn() {
        func lessons(_ word: String, after text: String) -> SwipeLessons {
            let lessons = SwipeLessons()
            let before = text + word
            lessons.lastTaught = SwipeLessons.Taught(
                lesson: SwipeLessons.Lesson(
                    traces: [], word: word, quality: .stood,
                    tail: String(before.suffix(SwipeLessons.tailLength)), whole: before.count <= SwipeLessons.tailLength
                ),
                swipes: []
            )
            return lessons
        }
        XCTAssertNil(lessons("no", after: "").erasing(1, from: "no se"), "the word after it")
        XCTAssertNil(lessons("no", after: "").erasing(3, from: "no se"), "and the space")
        XCTAssertNotNil(lessons("no", after: "").erasing(4, from: "no se"))
        XCTAssertNotNil(lessons("no", after: "").erasing(1, from: "no"))
        XCTAssertNil(lessons("no", after: "so ").erasing(1, from: "no"), "other text")
        XCTAssertNil(lessons("no", after: "").erasing(1, from: ""))
        // Long text is known by its end.
        let long = String(repeating: "word ", count: 20)
        XCTAssertNil(lessons("no", after: long).erasing(3, from: long + "no se"))
        XCTAssertNotNil(lessons("no", after: long).erasing(4, from: long + "no se"))
        let once = lessons("no", after: long)
        XCTAssertNotNil(once.erasing(1, from: long + "no"))
        XCTAssertNil(once.erasing(1, from: long + "n"), "taken back once")
    }

    /// Nothing is learned where Learn how I type may not learn: with it off, in a field that
    /// takes no autocorrect, and in a secure one.
    func testNothingIsLearnedWhereLearningIsOff() throws {
        let (_, plane, map) = try learningSwipeKeyboard()
        let keys = plane.engine.swipeKeys
        let path = SwipePath.through("hello", keys: keys)
        XCTAssertNotNil(plane.engine.swipeMapTrace(path: path, times: [], keys: keys, readings: ["hello"]))
        plane.engine.journal = nil
        XCTAssertNil(plane.engine.swipeMapTrace(path: path, times: [], keys: keys, readings: ["hello"]))
        swipe("hello", on: plane)
        swipe("world", on: plane)
        XCTAssertTrue(map.model.planes.isEmpty)
        XCTAssertNil(plane.engine.swipeRetries.lessons.staged)

        for forbid in [{ (field: FixtureTextTarget) in field.isSecureTextEntry = true }, { $0.autocorrectionType = .no }] {
            let (field, hidden, hiddenMap) = try learningSwipeKeyboard()
            forbid(field)
            hidden.engine.configureForField()
            XCTAssertNil(hidden.engine.swipeMapTrace(path: path, times: [], keys: keys, readings: ["hello"]))
            swipe("hello", on: hidden)
            swipe("world", on: hidden)
            XCTAssertTrue(hiddenMap.model.planes.isEmpty)
        }
    }

    /// Taps and swipes each learn from their own kind of touch: where a swipe starts is no
    /// tap for Learn how I type, and a tap teaches the swipe map nothing.
    func testASwipesStartIsNoTapAndATapTeachesTheSwipeMapNothing() throws {
        let (field, plane, map) = try learningSwipeKeyboard()
        let journal = try XCTUnwrap(plane.engine.journal)
        swipe("hello", on: plane)
        XCTAssertEqual(field.text, "hello")
        XCTAssertEqual(journal.current.tapCount, 0, "the swipe's touch-down on H is no tap")
        tap(.space, on: plane)
        for letter in "hi" { tap(.character(String(letter)), on: plane) }
        tap(.space, on: plane)
        XCTAssertEqual(journal.current.keys["h"]?.count, 1, "a tap on H still is")
        XCTAssertEqual(journal.current.keys["i"]?.count, 1)
        XCTAssertEqual(map.model.planes.first?.swipes, 1, "the swipe, once \"hi\" followed it")
        XCTAssertNil(map.model.planes.first?.keys["i"], "the taps taught the map nothing")
    }

    // MARK: - Reading it

    /// A thumb whose swipes run low and right of the keys: once the map has learned enough
    /// of them, the decoder reads such a path as a better fit for its word than against the
    /// keys as drawn, and until then exactly as before.
    func testSwipesReadBetterAgainstTheLearnedMap() throws {
        let (_, plane, map) = try learningSwipeKeyboard()
        let engine = plane.engine
        let keys = engine.swipeKeys
        let planeKey = try XCTUnwrap(SwipeMap.plane(of: engine.layout))
        let model = try XCTUnwrap(TypingDecoderModel.bundled("en"))
        var decoder = SwipeDecoder(model: model)
        let dx: CGFloat = 0.28, dy: CGFloat = 0.3
        let taught = [
            "hello", "world", "about", "people", "there", "would", "their", "which", "could", "think",
            "other", "after", "first", "never", "these", "going", "where", "being", "every", "great",
            "might", "still", "found", "house", "again", "place", "right", "small", "thing", "water",
            "young", "money", "night", "point", "today", "quite", "black", "major", "exactly", "zebra",
        ]
        let asked = ["before", "something", "through", "family", "morning", "question", "together", "problem", "always", "because"]
        func path(_ word: String) -> [CGPoint] {
            SwipePath.through(word, keys: keys, offset: CGVector(dx: dx * keys.pitch.width, dy: dy * keys.pitch.height))
        }

        XCTAssertNil(engine.swipeMapProfile)
        let before = asked.map { decoder.decode(path($0), keys: keys, limit: 8) }
        for word in taught {
            let touches = trace(word, keys: keys, dx: dx, dy: dy, plane: planeKey).observations(for: word)
            XCTAssertFalse(touches.isEmpty, word)
            map.learn(touches, plane: planeKey, priors: engine.swipeMapPriors(for: keys))
        }
        let profile = try XCTUnwrap(engine.swipeMapProfile, "forty swipes: the map is read")
        XCTAssertTrue(map.isActive(engine.layout))
        XCTAssertTrue(map.model.planes[0].engaged)
        XCTAssertGreaterThan(map.model.planes[0].gains.suffix(10).reduce(0, +), 0, "it explains the swipes better than the keys as drawn")
        let e = profile.gaussian(for: "e", prior: SwipeDecoder.KeyGaussians.bundled("en")?.entry(for: "e"))
        XCTAssertGreaterThan(e.muX, 0.12)
        XCTAssertGreaterThan(e.muY, 0.12)

        decoder.personal = profile
        let after = asked.map { decoder.decode(path($0), keys: keys, limit: 8) }
        var fitBefore = 0.0, fitAfter = 0.0, rightBefore = 0, rightAfter = 0
        for (index, word) in asked.enumerated() {
            let was = before[index].first { $0.text == word }
            let now = try XCTUnwrap(after[index].first { $0.text == word }, "\(word) is read with the map")
            // A word the drawn keys could not read at all fits as badly as the worst they did read.
            fitBefore += was?.geo ?? before[index].map(\.geo).max() ?? now.geo
            fitAfter += now.geo
            if before[index].first?.text == word { rightBefore += 1 }
            if after[index].first?.text == word { rightAfter += 1 }
        }
        XCTAssertLessThan(fitAfter, fitBefore, "the paths fit their words better")
        XCTAssertGreaterThanOrEqual(rightAfter, rightBefore)
        XCTAssertGreaterThanOrEqual(rightAfter, asked.count - 1, "and read as them")

        // A path through the keys as drawn still reads.
        XCTAssertEqual(decoder.decode(SwipePath.through("hello", keys: keys), keys: keys).first?.text, "hello")
        // The key plane's own decoder gets the map, and types with it.
        swipe(points: path("before"), on: plane)
        XCTAssertEqual(plane.swipe?.decoder.personal, profile)
        XCTAssertEqual(engine.swipedWord?.word, "before")
    }

    // MARK: - Where it is kept

    /// Each screen of a foldable iPhone has its own map, in its own file beside Adaptive
    /// touch's; a map is written as numbers a key, read back as it was, and cleared by Reset
    /// touch learning.
    func testEachScreenKeepsItsOwnMapAndAResetClearsIt() throws {
        XCTAssertEqual(SwipeMap.fileName(for: nil), SwipeMap.fileName)
        XCTAssertEqual(Set([SwipeMap.fileName(for: nil), SwipeMap.fileName(for: .folded), SwipeMap.fileName(for: .unfolded)]).count, 3)
        XCTAssertEqual(
            SwipeMap.defaultURL(for: .folded)?.deletingLastPathComponent(), AdaptiveTouch.defaultURL?.deletingLastPathComponent()
        )
        XCTAssertEqual(SwipeMap.allURLs.count, 3)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SwipeMapFiles-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = AdaptiveTouchSettings(defaults: defaults)
        let foldedURL = folder.appendingPathComponent(SwipeMap.fileName(for: .folded))
        let unfoldedURL = folder.appendingPathComponent(SwipeMap.fileName(for: .unfolded))
        let (_, plane) = try swipeKeyboard()
        let keys = plane.engine.swipeKeys

        let folded = SwipeMap(storage: .file(foldedURL), place: .folded, settings: settings)
        for _ in 0..<SwipeMap.saveEvery {
            folded.learn(trace("hello", keys: keys, dx: 0.2).observations(for: "hello"), plane: 11, priors: [:])
        }
        SwipeMap.waitForWrites()
        XCTAssertTrue(FileManager.default.fileExists(atPath: foldedURL.path), "saved every few swipes")
        folded.learn(trace("world", keys: keys, dx: 0.2).observations(for: "world"), plane: 11, priors: [:])
        folded.save()
        SwipeMap.waitForWrites()
        XCTAssertEqual(SwipeMap(storage: .file(foldedURL), place: .folded, settings: settings).model, folded.model)
        XCTAssertFalse(FileManager.default.fileExists(atPath: unfoldedURL.path), "the inner screen learned nothing")
        XCTAssertTrue(SwipeMap(storage: .file(unfoldedURL), place: .unfolded, settings: settings).model.planes.isEmpty)

        // Only numbers a key: no word and no path.
        let stored = try XCTUnwrap(String(data: Data(contentsOf: foldedURL), encoding: .utf8))
        XCTAssertFalse(stored.contains("hello"))
        XCTAssertFalse(stored.contains("world"))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(stored.utf8)) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["version", "generation", "planes"])

        // Reset touch learning.
        settings.requestReset()
        folded.applyResetIfNeeded()
        SwipeMap.waitForWrites()
        XCTAssertTrue(folded.model.planes.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: foldedURL.path))
        folded.learn(trace("hello", keys: keys).observations(for: "hello"), plane: 11, priors: [:])
        folded.save()
        SwipeMap.waitForWrites()
        XCTAssertEqual(SwipeMap(storage: .file(foldedURL), place: .folded, settings: settings).model.planes.first?.swipes, 1)
        settings.requestReset()
        XCTAssertTrue(
            SwipeMap(storage: .file(foldedURL), place: .folded, settings: settings).model.planes.isEmpty,
            "a file from before the reset is not read"
        )
    }

    /// The keyboard's one map follows the screen it is on: without Full Access each screen's
    /// lives in memory and is kept while the keyboard is on the other; with Learn how I type
    /// off there is none.
    func testTheKeyboardsMapFollowsTheScreenItIsOn() {
        let settings = AdaptiveTouchSettings(defaults: defaults)
        defer { _ = SwipeMap.shared(enabled: false, persistent: false, place: nil, settings: settings) }
        XCTAssertNil(SwipeMap.shared(enabled: false, persistent: false, place: nil, settings: settings))
        let phone = SwipeMap.shared(enabled: true, persistent: false, place: nil, settings: settings)
        XCTAssertEqual(phone?.storage, .memory)
        XCTAssertTrue(SwipeMap.shared(enabled: true, persistent: false, place: nil, settings: settings) === phone)
        let folded = SwipeMap.shared(enabled: true, persistent: false, place: .folded, settings: settings)
        XCTAssertEqual(folded?.place, .folded)
        XCTAssertFalse(folded === phone)
        let unfolded = SwipeMap.shared(enabled: true, persistent: false, place: .unfolded, settings: settings)
        XCTAssertFalse(unfolded === folded)
        XCTAssertTrue(SwipeMap.shared(enabled: true, persistent: false, place: .folded, settings: settings) === folded, "folded again")
        XCTAssertTrue(SwipeMap.current === folded)
        XCTAssertNil(SwipeMap.shared(enabled: false, persistent: false, place: .folded, settings: settings))
        XCTAssertNil(SwipeMap.current)
        XCTAssertFalse(
            SwipeMap.shared(enabled: true, persistent: false, place: .folded, settings: settings) === folded,
            "switched off, what was only in memory is gone"
        )
    }

    /// A key plane is a screen, a way up and a layout: each learns apart.
    func testAKeyPlaneIsAScreenAWayUpAndALayout() throws {
        let phone = try XCTUnwrap(SwipeMap.plane(of: engine.layout))
        XCTAssertEqual(SwipeMap.plane(of: engine.layout), phone, "the same keys, the same plane")
        engine.performBatchUpdates {
            engine.posture = .cover
            engine.width = 466
        }
        let cover = try XCTUnwrap(SwipeMap.plane(of: engine.layout))
        XCTAssertNotEqual(cover, phone)
        engine.performBatchUpdates {
            engine.posture = .unfoldedTall
            engine.width = 655
            engine.windowInset = 7
        }
        XCTAssertNotEqual(try XCTUnwrap(SwipeMap.plane(of: engine.layout)), cover)
        tap(.layerSwitch(.numbers))
        XCTAssertNil(SwipeMap.plane(of: engine.layout), "no swipes off the letters page")
    }
}

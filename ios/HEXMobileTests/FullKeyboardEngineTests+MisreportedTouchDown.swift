import UIKit
import XCTest
@testable import HEX

/// A touch-down iOS reported in the wrong place (`MisreportedTouchDown`): the samples are the
/// ones a Duo logged right after it was unfolded (Record typing logs, 2026-12-22), in seconds.
extension FullKeyboardEngineTests {
    /// The keyboard as that session had it: 655 pt wide on the inner screen, still at the cover
    /// screen's metrics, with "hello" in the field.
    private func justUnfoldedKeyboard(_ text: String = "hello") throws -> (FixtureTextTarget, KeyboardKeyPlaneView) {
        let (field, plane) = try swipeKeyboard(text)
        plane.engine.performBatchUpdates {
            plane.engine.posture = .cover
            plane.engine.width = 655
        }
        let layout = plane.engine.layout
        XCTAssertEqual(layout.hitTest(CGPoint(x: 465.67, y: 164.33))?.kind, .character("n"), "where iOS put the touch-down")
        XCTAssertEqual(layout.hitTest(CGPoint(x: 609.33, y: 164.67))?.kind, .delete, "where the finger was")
        return (field, plane)
    }

    private func at(_ x: CGFloat, _ y: CGFloat, _ time: TimeInterval) -> TypingLogTouchSample {
        TypingLogTouchSample(point: CGPoint(x: x, y: y), timestamp: time)
    }

    /// A tap on delete: iOS put the touch-down on n at the cover screen's last pixel, and the
    /// finger's own place in a move 8.3 ms later. That move was read as a swipe from n to
    /// delete and typed " kl"; now the press starts over on delete and deletes.
    func testATapOnDeleteWhoseTouchDownIOSMisreportedDeletes() throws {
        let (field, plane) = try justUnfoldedKeyboard()
        var ticks: [KeyKind] = []
        plane.onKeyDown = { ticks.append($0) }

        plane.began(id: 4, sample: at(465.67, 164.33, 611_488.858661))
        XCTAssertEqual(plane.engine.touches[4]?.key.kind, .character("n"))
        plane.moved(id: 4, sample: at(609.33, 164.67, 611_488.866995))
        XCTAssertFalse(plane.swipe?.isSwiping == true, "never a swipe")
        XCTAssertEqual(plane.engine.touches[4]?.key.kind, .delete)
        XCTAssertEqual(field.text, "hell", "delete acts as it goes down")
        plane.ended(id: 4, sample: at(609.33, 164.67, 611_488.904498))
        XCTAssertEqual(field.text, "hell", "and nothing is typed")
        XCTAssertTrue(plane.engine.touches.isEmpty)
        XCTAssertEqual(ticks, [.character("n")], "one press, one tick")

        // The next sample came with the touch-down's own timestamp as often as a frame later.
        plane.began(id: 10, sample: at(465.67, 177.33, 611_490.575465))
        plane.moved(id: 10, sample: at(613, 177.67, 611_490.575465))
        plane.ended(id: 10, sample: at(613, 177.67, 611_490.612968))
        XCTAssertEqual(field.text, "hel")
        XCTAssertFalse(plane.swipe?.isSwiping == true)
    }

    /// The same on a letter: a tap on p came down on i and typed " i'll".
    func testATapOnALetterWhoseTouchDownIOSMisreportedTypesThatLetter() throws {
        let (field, plane) = try justUnfoldedKeyboard("a")
        XCTAssertEqual(plane.engine.layout.hitTest(CGPoint(x: 465.67, y: 63))?.kind, .character("i"))
        plane.began(id: 2, sample: at(465.67, 63, 611_487.291868))
        plane.moved(id: 2, sample: at(619, 63.33, 611_487.300202))
        plane.ended(id: 2, sample: at(619, 63.33, 611_487.354374))
        XCTAssertEqual(field.text, "ap")
    }

    /// A tap too quick for a move: its lift is the first sample to say where the finger was.
    func testATapThatLiftsBeforeItMovesStartsOverAtItsLift() throws {
        let (field, plane) = try justUnfoldedKeyboard()
        plane.began(id: 4, sample: at(465.67, 164.33, 611_488.858661))
        plane.ended(id: 4, sample: at(609.33, 164.67, 611_488.866995))
        XCTAssertEqual(field.text, "hell")
        XCTAssertTrue(plane.engine.touches.isEmpty)
    }

    /// A finger never gets that far that soon: the fastest first samples of the same day's
    /// real touches, a swipe that sets off at 2,400 pt a second, a jump that comes late, and
    /// fixture samples without a time are all left alone.
    func testOnlyAJumpNoFingerMakesIsAMisreportedTouchDown() {
        let down = at(465.67, 164.33, 100)
        XCTAssertTrue(MisreportedTouchDown.isMisreported(down, next: at(609.33, 164.67, 100.0083)))
        XCTAssertTrue(MisreportedTouchDown.isMisreported(down, next: at(609.33, 164.67, 100)), "the same timestamp")
        XCTAssertTrue(MisreportedTouchDown.isMisreported(down, next: at(520, 164.67, 100.0083)), "the nearest key over")
        XCTAssertFalse(MisreportedTouchDown.isMisreported(down, next: at(479.17, 164.33, 100.0083)), "13.5 pt in 8.3 ms")
        XCTAssertFalse(MisreportedTouchDown.isMisreported(down, next: at(493.27, 164.33, 100.0208)), "27.6 pt in 20.8 ms")
        XCTAssertFalse(MisreportedTouchDown.isMisreported(down, next: at(505.67, 164.33, 100.0167)), "40 pt in 16.7 ms")
        XCTAssertFalse(MisreportedTouchDown.isMisreported(down, next: at(609.33, 164.67, 100.06)), "a late first sample")
        XCTAssertFalse(MisreportedTouchDown.isMisreported(at(465.67, 164.33, 0), next: at(609.33, 164.67, 0)), "no times")
    }

    /// A real swipe and a real slide onto delete, with their touches' own times, go as before.
    func testRealSwipesAndSlidesAreNotStartedOver() throws {
        var (field, plane) = try swipeKeyboard()
        var time: TimeInterval = 500
        let path = SwipePath.through("hello", keys: plane.engine.swipeKeys)
        plane.began(id: 50, sample: TypingLogTouchSample(point: path[0], timestamp: time))
        for point in path.dropFirst() {
            time += 1.0 / 60
            plane.moved(id: 50, sample: TypingLogTouchSample(point: point, timestamp: time))
        }
        plane.ended(id: 50, sample: TypingLogTouchSample(point: path[path.count - 1], timestamp: time + 0.01))
        XCTAssertEqual(field.text, "hello")

        // m's edge onto delete, 12 pt a frame: `slideOntoDelete`'s press, not a restart.
        (field, plane) = try swipeKeyboard("hello")
        let layout = plane.engine.layout
        let delete = try XCTUnwrap(layout.key(.delete)), m = try XCTUnwrap(layout.key(.character("m")))
        var point = CGPoint(x: m.hitFrame.maxX - 2, y: m.frame.midY)
        time = 600
        plane.began(id: 51, sample: TypingLogTouchSample(point: point, timestamp: time))
        XCTAssertEqual(plane.engine.touches[51]?.key.kind, .character("m"))
        while point.x < delete.frame.midX {
            point.x += 12
            time += 1.0 / 120
            plane.moved(id: 51, sample: TypingLogTouchSample(point: point, timestamp: time))
        }
        plane.ended(id: 51, sample: TypingLogTouchSample(point: point, timestamp: time + 0.03))
        XCTAssertEqual(field.text, "hell")
    }

    /// A touch-down that already acted is not taken back: delete deleted once and stays the
    /// touch's key, wherever its next sample says the finger is.
    func testATouchDownThatAlreadyActedStays() throws {
        let (field, plane) = try justUnfoldedKeyboard()
        XCTAssertEqual(plane.engine.layout.hitTest(CGPoint(x: 619, y: 63.33))?.kind, .character("p"))
        plane.began(id: 7, sample: at(609.33, 164.67, 700))
        XCTAssertEqual(field.text, "hell")
        plane.moved(id: 7, sample: at(619, 63.33, 700.0083))
        XCTAssertEqual(plane.engine.touches[7]?.key.kind, .delete)
        plane.ended(id: 7, sample: at(619, 63.33, 700.05))
        XCTAssertEqual(field.text, "hell", "one delete, no letter")
    }

    /// The touch-down on n counted as a tap on n in Learn how I type before the finger's own
    /// place came: 20 of them in that session pulled n, i and j's learned centres to the
    /// cover screen's last pixel. The tap is taken back with the touch-down.
    func testAMisreportedTouchDownTeachesNoTap() throws {
        let (field, plane) = try justUnfoldedKeyboard()
        let journalDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hex-journal-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: journalDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: journalDir) }
        let journalSettings = TypingJournalSettings(defaults: defaults)
        journalSettings.isEnabled = true
        let journal = TypingJournal(directory: journalDir, settings: journalSettings)
        plane.engine.journal = journal
        // This keyboard was told it is on the cover screen, so its taps are that screen's.
        func taps(on letter: String) -> TypingJournalKeyStats? {
            journal.current.placeKeys[TouchLearningPlace.folded.rawValue]?[letter]
        }

        // A tap on delete, down on n.
        plane.began(id: 1, sample: at(465.67, 164.33, 500))
        XCTAssertEqual(taps(on: "n")?.count, 1, "counted at the touch-down, as every tap is")
        plane.moved(id: 1, sample: at(609.33, 164.67, 500.0083))
        plane.ended(id: 1, sample: at(609.33, 164.67, 500.0458))
        XCTAssertEqual(field.text, "hell")
        XCTAssertNil(taps(on: "n"), "no tap on n: the finger was never there")

        // A tap on p, down on i: p learns the tap, where the finger was.
        let p = try XCTUnwrap(plane.engine.layout.key(.character("p")))
        plane.began(id: 2, sample: at(465.67, 63, 501))
        plane.moved(id: 2, sample: at(619, 63.33, 501.0083))
        plane.ended(id: 2, sample: at(619, 63.33, 501.0625))
        XCTAssertEqual(field.text, "hellp")
        XCTAssertNil(taps(on: "i"))
        let learned = try XCTUnwrap(taps(on: "p"))
        XCTAssertEqual(learned.count, 1)
        XCTAssertEqual(learned.dx, Double((619 - p.frame.midX) / p.frame.width), accuracy: 1e-9)

        // A real tap on n before a misreported one keeps its own count and offset.
        let n = try XCTUnwrap(plane.engine.layout.key(.character("n")))
        let own = CGPoint(x: n.frame.midX + 3, y: n.frame.midY)
        plane.began(id: 3, sample: at(own.x, own.y, 502))
        plane.ended(id: 3, sample: at(own.x, own.y, 502.05))
        plane.began(id: 4, sample: at(465.67, 164.33, 503))
        plane.ended(id: 4, sample: at(609.33, 164.67, 503.0083))
        let kept = try XCTUnwrap(taps(on: "n"))
        XCTAssertTrue(journal.current.keys.isEmpty, "none of it in the averages every screen shares")
        XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(kept.dx, Double(3 / n.frame.width), accuracy: 1e-9)
    }

    /// With the posture read right (`KeyboardPosture.screenSize`) the keys are the inner
    /// screen's, and iOS still puts the touch-down at the cover screen's last pixel: the
    /// press starts over there too.
    func testAMisreportedTouchDownOnTheInnerScreensOwnKeysStartsOver() throws {
        let (field, plane) = try swipeKeyboard("hello")
        plane.engine.performBatchUpdates {
            plane.engine.posture = .unfoldedTall
            plane.engine.windowInset = 7
            plane.engine.width = 655
        }
        let layout = plane.engine.layout
        let delete = try XCTUnwrap(layout.key(.delete))
        let down = CGPoint(x: 465.67, y: delete.frame.midY - 0.33)
        XCTAssertNotNil(layout.hitTest(down)?.character, "the cover's last pixel is on a letter here too")
        plane.began(id: 1, sample: at(down.x, down.y, 600))
        plane.moved(id: 1, sample: at(delete.frame.midX, delete.frame.midY, 600.0083))
        plane.ended(id: 1, sample: at(delete.frame.midX, delete.frame.midY, 600.0458))
        XCTAssertEqual(field.text, "hell")
        XCTAssertFalse(plane.swipe?.isSwiping ?? true)
    }
}

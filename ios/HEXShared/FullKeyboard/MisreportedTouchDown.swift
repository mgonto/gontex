import CoreGraphics
import Foundation

/// A touch-down iOS reported in the wrong place, told by the finger's next sample.
///
/// On the iPhone Duo, a keyboard that comes up right after the phone is unfolded can still be
/// in the cover screen's scene: its window reports the 466 pt cover screen while the keys are
/// 655 pt wide (`KeyboardPosture.screenSize` reads the posture right all the same; before it
/// did, the keys drew at the cover's metrics). iOS then reports every touch-down to
/// the right of that screen's edge at x 465.67, the screen's last pixel, and the finger's own
/// position in the next sample: a touch frame later, or at the same timestamp. A tap on
/// delete arrived as a touch-down on n and a move of 150 pt onto delete, which Swipe typing
/// read as a swipe and typed "kl" or "np" for (Record typing logs, 2026-12-22: 20 taps in a
/// row in one session, 17 of them on delete, the others on p and l).
///
/// No finger moves that far in a frame. In the same day's log a real finger's first sample
/// was at most 13.5 pt from its touch-down after 8.3 ms and 27.6 pt after 20.8 ms (1,600 pt a
/// second); the misreported ones were 130 to 165 pt away after 8.3 ms or none.
/// `KeyboardKeyPlaneView.restartMisreportedDown` presses such a touch again where the finger is.
nonisolated enum MisreportedTouchDown {
    /// The finger's first sample after its touch-down came this soon after it, at most: a
    /// touch frame or two (8.3 ms each at 120 Hz, 16.7 ms at 60 Hz).
    static let window: TimeInterval = 0.02
    /// And lay at least this far from the touch-down,
    static let distance: CGFloat = 40
    /// and farther than a finger at this many points a second would be.
    static let speed: CGFloat = 5000

    /// Whether `next`, a finger's first sample after `down`, shows that `down` was reported in
    /// the wrong place. Samples without a time (0, as fixtures pass) never do.
    static func isMisreported(_ down: TypingLogTouchSample, next: TypingLogTouchSample) -> Bool {
        guard down.timestamp > 0, next.timestamp >= down.timestamp else { return false }
        let elapsed = next.timestamp - down.timestamp
        guard elapsed <= window else { return false }
        let travelled = hypot(next.point.x - down.point.x, next.point.y - down.point.y)
        return travelled >= max(distance, speed * CGFloat(elapsed))
    }
}

import UIKit

/// Touch bookkeeping that is no key's own: dropping a selection's finger, and dropping every
/// finger when the keyboard goes away or the field changes under it.
@MainActor
extension FullKeyboardEngine {
    func removeSelectionTouch(_ id: Int) {
        touches.removeValue(forKey: id)
        touchOrder.removeAll { $0 == id }
    }

    /// A touch-down iOS reported in the wrong place is taken back
    /// (`KeyboardKeyPlaneView.restartMisreportedDown`): its touch goes as a cancelled one does,
    /// and Learn how I type forgets the tap `touchBegan` counted on a key the finger never
    /// touched.
    func takeBackTouchDown(id: Int) {
        if let touch = touches[id], touch.key.character != nil, !touch.claimed {
            learning?.forgetTap(on: touch.key, at: touch.startPoint, in: learningPlace)
        }
        touchCancelled(id: id)
    }

    func cancelAllTouches() {
        let hadTouches = !touches.isEmpty || activeAccentMenu != nil || isSwiping || trackpadSelectionState.session != nil
        trackpadSelectionState.session = nil
        touches.removeAll()
        touchOrder.removeAll()
        isSwiping = false
        swipePreview = nil
        activeAccentMenu = nil
        activeAccentTouchID = nil
        if shift.isHeld {
            shift.shiftUp()
            logState("cancel")
        }
        if hadTouches { onChange?() }
    }
}

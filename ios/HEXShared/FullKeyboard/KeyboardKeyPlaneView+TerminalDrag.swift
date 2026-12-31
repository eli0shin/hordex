import UIKit

/// A key pressed together with the space bar while text is selected in Horde's terminal. Typing
/// would clear the selection, so it waits: if either finger lifts before the space bar's hold is up
/// both are typed in order, and if both stay down they move the selection's ends.
struct HeldBackKey {
    let first: Int
    var firstMoved: TypingLogTouchSample?
    let id: Int
    let began: TypingLogTouchSample
    var moved: TypingLogTouchSample?

    /// Keeps only where the finger got to, as nothing follows it until the key is typed.
    mutating func move(_ touch: Int, to sample: TypingLogTouchSample) -> Bool {
        switch touch {
        case first: firstMoved = sample
        case id: moved = sample
        default: return false
        }
        return true
    }
}

@MainActor
extension KeyboardKeyPlaneView {
    func holdsBack(id: Int, sample: TypingLogTouchSample) -> Bool {
        guard engine.touches.count == 1, let (first, touch) = engine.touches.first,
              !touch.isTrackpad, !touch.isLanguageSwipe, swipe?.owns(first) != true,
              touch.key.kind == .space || engine.keyKind(at: sample.point) == .space,
              engine.takesTerminalDrag else { return false }
        heldBack = HeldBackKey(first: first, id: id, began: sample)
        if touch.key.kind != .space {
            cancelAccentTimer(for: first)
            stopDeleteRepeat()
            armTrackpadHold(for: id)
        } else if accentHoldWork[first] == nil {
            // It slid too far for the trackpad by the time its hold was up.
            armTrackpadHold(for: first)
        }
        return true
    }

    /// Types the key that waited, as if it went down just now.
    func typeHeldBack() {
        guard let held = heldBack else { return }
        heldBack = nil
        cancelAccentTimer(for: held.id)
        press(id: held.id, sample: held.began)
        if let sample = held.firstMoved { moved(id: held.first, sample: sample) }
        if let sample = held.moved { moved(id: held.id, sample: sample) }
    }

    /// The space bar was held `trackpadHoldDelay`.
    func spaceHeld(id: Int) {
        guard let held = heldBack else {
            engine.holdSpace(forTouch: id)
            return
        }
        guard engine.takesTerminalDrag, let first = engine.touches[held.first] else {
            typeHeldBack()
            return
        }
        heldBack = nil
        for id in [held.first, held.id] {
            cancelAccentTimer(for: id)
            swipe?.forget(id)
        }
        stopDeleteRepeat()
        finishDeleteSwipe(for: held.first)
        engine.beginTerminalDrag([
            (held.first, held.firstMoved?.point ?? first.point),
            (held.id, held.moved?.point ?? held.began.point),
        ])
    }
}

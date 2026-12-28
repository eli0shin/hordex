import UIKit

/// Hands a key's own touches to UIKit's `handleInputModeList(from:with:)` as its real events, as
/// Apple documents: a tap switches to the next keyboard, a hold (0.2 s) or a slide up opens the
/// list, and lifting over the list picks that keyboard. The full keyboard's globe and Code from
/// Messages chip and the dictation bar's globe all go through here.
///
/// Where Apple's keyboard is split (the Duo unfolded and upright), a lift on the key that never
/// left it isn't passed on, so UIKit's hold opens the list instead of switching to the next
/// keyboard. iOS 27.2's switch to the next keyboard can end the app being typed in there
/// (TestFlight build 121, iPhone Duo: `-[UIKeyboardLayoutStar activationIndicatorView]` reads
/// one key past the end of a split keyboard not laid out yet, to show its language); a pick
/// from the list doesn't show that indicator.
@MainActor
final class InputModeListTouch {
    /// This touch went off the key before lifting.
    private var leftKey = false

    /// `alwaysHoldsBackTap`: a tap opens the list everywhere (Code from Messages, where the next
    /// keyboard could be Emoji). Otherwise only where Apple's keyboard may be split: the Duo
    /// unfolded and upright, or its posture not known yet.
    func forward(_ sender: UIView, with event: UIEvent, to controller: UIInputViewController, alwaysHoldsBackTap: Bool = false) {
        if let touch = event.touches(for: sender)?.first {
            let holdsBackTap = alwaysHoldsBackTap || KeyboardPosture.current(in: sender.window)?.splitsKeyboard ?? true
            let onKey = sender.bounds.contains(touch.location(in: sender))
            if touch.phase == .began { leftKey = false }
            if touch.phase == .moved, !onKey { leftKey = true }
            guard Self.passes(phase: touch.phase, onKey: onKey, leftKey: leftKey, appleKeyboardSplits: holdsBackTap) else { return }
        }
        controller.handleInputModeList(from: sender, with: event)
    }

    static func passes(phase: UITouch.Phase, onKey: Bool, leftKey: Bool, appleKeyboardSplits: Bool) -> Bool {
        !(appleKeyboardSplits && phase == .ended && onKey && !leftKey)
    }
}

extension UIWindow {
    /// The screen a keyboard's window is on, for its key sizes, the typing log, and which touches
    /// iOS may have moved (`TouchDownQueue`).
    var keyboardScreen: UIScreen { windowScene?.screen ?? screen }
}

extension KeyboardPosture {
    /// The Duo's screen as it is now. After it opens, iOS sometimes leaves the keyboard's window on
    /// the closed phone's screen (Record typing logs, iOS 27.3.1). A keyboard 600 pt wide is on the
    /// open one: closed it is at most 528. A view as tall as the closed screen is iOS's stand-in
    /// before the keyboard has its size, and says nothing.
    nonisolated static func screenSize(reported: CGSize, keyboard: CGSize) -> CGSize {
        let closedSide = min(reported.width, reported.height)
        guard closedSide < 600, keyboard.width >= 600, keyboard.height < closedSide else { return reported }
        return keyboard.width > 669 ? CGSize(width: 951, height: 669) : CGSize(width: 669, height: 951)
    }

    /// The posture as `window` shows it now; nil on the Duo before the keyboard has a window,
    /// where Hex takes Apple's keyboard to be split.
    @MainActor static func current(in window: UIWindow?) -> KeyboardPosture? {
        guard FullKeyboardView.isFoldable else { return .phone }
        guard let window else { return nil }
        return current(screenSize: screenSize(reported: window.keyboardScreen.bounds.size, keyboard: window.bounds.size), isFoldable: true)
    }
}

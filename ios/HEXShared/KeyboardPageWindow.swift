import UIKit

/// Where the keyboard's capture page (`KeyboardWebCapture`) is: in the keyboard's view, or in a
/// small window of its own while the keyboard is hidden, as WebKit mutes the microphone of a page
/// that is in no window.
@MainActor
final class KeyboardPageWindow {
    private let page: UIView
    private var window: UIWindow?

    init(page: UIView) {
        self.page = page
    }

    func attach(to host: UIView) {
        if page.superview !== host { host.addSubview(page) }
        window = nil
    }

    func detach() {
        page.removeFromSuperview()
        window = nil
    }

    /// An iPhone Duo that opens or closes gives the keyboard's window another scene, with the page
    /// still in it. WebKit holds on to that scene, and then takes the page's move to its own window
    /// for its app going to the background: it stops the microphone. Taking the page out of the
    /// keyboard's view and back in makes WebKit let the scene go first.
    func moveToOwnWindow() {
        guard window == nil, let host = page.superview, let scene = page.window?.windowScene else { return }
        page.removeFromSuperview()
        host.addSubview(page)
        let own = UIWindow(windowScene: scene)
        own.frame = page.frame
        own.isUserInteractionEnabled = false
        own.backgroundColor = .clear
        own.addSubview(page)
        own.isHidden = false
        window = own
    }
}

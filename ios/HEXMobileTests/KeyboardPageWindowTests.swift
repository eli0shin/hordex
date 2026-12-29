import XCTest
@testable import HEX

@MainActor
final class KeyboardPageWindowTests: XCTestCase {
    private final class Page: UIView {
        var windows: [UIWindow?] = []
        override func didMoveToWindow() {
            super.didMoveToWindow()
            windows.append(window)
        }
    }

    private func keyboard() throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.isHidden = false
        return window
    }

    /// Opening an iPhone Duo gives the keyboard's window another scene under the page, which
    /// WebKit holds on to until the page leaves the window. A page moved straight to its own window
    /// lost its microphone.
    func testThePageEntersTheKeyboardsWindowAgainBeforeItMovesToItsOwn() throws {
        let keyboard = try keyboard()
        let page = Page()
        let place = KeyboardPageWindow(page: page)
        place.attach(to: keyboard)
        page.windows = []

        place.moveToOwnWindow()

        let own = try XCTUnwrap(page.window)
        XCTAssertFalse(own === keyboard)
        XCTAssertFalse(own.isHidden)
        let reentered = try XCTUnwrap(page.windows.firstIndex { $0 === keyboard }, "it never entered the keyboard's window again")
        XCTAssertTrue(page.windows[..<reentered].contains { $0 == nil }, "it has to leave first")
        XCTAssertTrue(page.windows.last! === own)
    }

    func testThePageGoesBackToTheKeyboardThatIsShown() throws {
        let hidden = try keyboard(), shown = try keyboard()
        let page = Page()
        let place = KeyboardPageWindow(page: page)
        place.attach(to: hidden)
        place.moveToOwnWindow()
        place.attach(to: shown)
        XCTAssertTrue(page.window === shown)
        place.moveToOwnWindow()
        XCTAssertFalse(page.window === shown, "the next turn moves it out again")
        place.detach()
        XCTAssertNil(page.window)
    }
}

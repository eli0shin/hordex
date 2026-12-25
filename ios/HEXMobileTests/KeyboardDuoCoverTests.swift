import CoreGraphics
import XCTest
@testable import HEX

/// The iPhone Duo folded, against Eli's screenshot of Apple's keyboard on its 466 pt cover screen
/// (iOS 27.3, 3 px per point): q starts 18.67 pt in, p ends 16 pt from the other side, and the
/// bottom row stands on the letters' columns.
final class KeyboardDuoCoverTests: XCTestCase {
    private let screenWidth: CGFloat = 466

    /// The two views iOS gives a third-party keyboard on the cover screen: the whole screen,
    /// and an inset platter with the 7 pt the simulator gives.
    private func coverLayouts() -> [(layout: KeyboardLayout, windowInset: CGFloat)] {
        [
            (layout: KeyboardLayout(width: 466, showsGlobe: true, posture: .cover), windowInset: 0),
            (layout: KeyboardLayout(width: 452, showsGlobe: true, posture: .cover, windowInset: 7), windowInset: 7),
        ]
    }

    /// Apple's keycaps start 18.67 pt in from the screen's side, so Hex's do too, counting the
    /// platter's inset whichever way iOS splits it between the view's frame and its width.
    func testCoverKeysStartAsFarInAsApples() {
        for (layout, windowInset) in coverLayouts() {
            let q = layout.key(.character("q"))!.frame
            let p = layout.key(.character("p"))!.frame
            XCTAssertEqual(windowInset + q.minX, 18.67, accuracy: 0.5, "q on the \(layout.width) pt view")
            XCTAssertEqual(windowInset + p.maxX, screenWidth - 16, accuracy: 0.5, "p on the \(layout.width) pt view")
        }
    }

    /// Every key on the letters page and the bottom row, as Apple's on Eli's phone: x, width and
    /// top on the screen, with the Hex key in the dictation key's place.
    func testCoverKeysAreApples() {
        let apple: [(KeyKind, x: CGFloat, width: CGFloat, top: CGFloat)] = [
            (.character("q"), 18.7, 37.7, 429), (.character("p"), 412.3, 37.7, 429),
            (.character("a"), 40.3, 37.7, 485), (.character("l"), 390.3, 37.7, 485),
            (.shift, 18.7, 50.7, 541), (.character("z"), 84, 37.7, 541), (.delete, 399, 51, 541),
            (.layerSwitch(.numbers), 18.7, 37.7, 597), (.globe, 62.3, 37.7, 597), (.emoji, 106, 37.7, 597),
            (.space, 149.7, 191, 597), (.hex, 346.7, 37.7, 597), (.returnKey, 390.3, 59.7, 597),
        ]
        for showsBar in [true, false] {
            let layout = KeyboardLayout(width: 466, showsGlobe: true, showsEmoji: true, posture: .cover, showsBar: showsBar)
            // The view ends 646 pt down the 678 pt screen.
            let viewTop = 646 - layout.totalHeight
            for (kind, x, width, top) in apple {
                let frame = layout.key(kind)!.frame
                XCTAssertEqual(frame.minX, x, accuracy: 0.6, "\(kind)")
                XCTAssertEqual(frame.width, width, accuracy: 0.6, "\(kind)")
                XCTAssertEqual(viewTop + frame.minY, top, accuracy: 0.6, "\(kind)")
                XCTAssertEqual(frame.height, 45, accuracy: 0.1, "\(kind)")
            }
        }
    }

    /// Folded, row 4 stands on the letters' columns: with a globe 123, globe and emoji under q, w
    /// and e, the Hex key under i and return from o; without one, 123 runs to z.
    func testCoverBottomRowStandsOnTheLettersColumns() {
        for (layout, _) in coverLayouts() {
            func frame(_ kind: KeyKind) -> CGRect { layout.key(kind)!.frame }
            let name = "\(layout.width) pt view"
            for (key, letter) in [(KeyKind.layerSwitch(.numbers), "q"), (.globe, "w")] {
                XCTAssertEqual(frame(key).minX, frame(.character(letter)).minX, accuracy: 0.001, name)
                XCTAssertEqual(frame(key).width, frame(.character(letter)).width, accuracy: 0.001, name)
            }
            XCTAssertEqual(frame(.hex).maxX + layout.metrics.gap, frame(.returnKey).minX, accuracy: 0.001, name)
            XCTAssertEqual(frame(.returnKey).minX, frame(.character("m")).maxX + layout.metrics.gap, accuracy: 0.001, name)
            XCTAssertEqual(frame(.returnKey).maxX, frame(.character("p")).maxX, accuracy: 0.001, name)
        }
        let plain = KeyboardLayout(width: 466, showsEmoji: true, posture: .cover)
        XCTAssertEqual(plain.key(.emoji)!.frame.minX, plain.key(.character("z"))!.frame.minX, accuracy: 0.001)
    }

    /// Everywhere else row 4's leading keys stay one letter wide from the edge, as they were.
    func testOnlyTheFoldedCoverScreenWidensThePageKey() {
        for layout in [
            KeyboardLayout(width: 528, orientation: .landscape, showsGlobe: true, posture: .cover, windowInset: 75),
            KeyboardLayout(width: 874, orientation: .landscape, showsEmoji: true),
            KeyboardLayout(width: 655, posture: .unfoldedTall, windowInset: 7),
            KeyboardLayout(width: 402),
        ] {
            XCTAssertNil(layout.metrics.bottomRowLeadColumn, "\(layout.width) pt \(layout.posture)")
        }
        let landscape = KeyboardLayout(width: 528, orientation: .landscape, showsGlobe: true, posture: .cover, windowInset: 75)
        let page = landscape.key(.layerSwitch(.numbers))!.frame
        let q = landscape.key(.character("q"))!.frame
        let globe = landscape.key(.globe)!.frame
        XCTAssertEqual(page.width, q.width, accuracy: 0.001)
        XCTAssertEqual(globe.minX, q.maxX + landscape.metrics.gap, accuracy: 0.001)
    }

    /// Folded, Apple's key labels are 0.875 of its upright iPhone's: its 123's label is 70 px
    /// wide there against Hex's 80 at 2.95 px per point (iOS 27.2). So the cover draws every
    /// label smaller, and every other layout keeps the iPhone's sizes.
    @MainActor
    func testOnlyTheFoldedCoverScreenDrawsSmallerLabels() {
        let cover = KeyboardLayout(width: 466, showsGlobe: true, posture: .cover)
        XCTAssertEqual(cover.keyLabelScale, 0.875, accuracy: 0.0001)
        let styles: [KeyboardKeyPlaneView.LabelStyle] = [
            .lowercase, .capital, .symbol, .pageKey, .symbolsPageKey,
        ]
        for style in styles {
            XCTAssertLessThan(style.scaled(by: cover.keyLabelScale).size, style.size)
        }
        XCTAssertEqual(styles[0].scaled(by: cover.keyLabelScale).size, 24.5 * 0.875, accuracy: 0.0001)

        for layout in [
            KeyboardLayout(width: 402),
            KeyboardLayout(width: 655, posture: .unfoldedTall, windowInset: 7),
            KeyboardLayout(width: 801, posture: .unfoldedWide, windowInset: 75),
            KeyboardLayout(width: 528, orientation: .landscape, showsGlobe: true, posture: .cover, windowInset: 75),
        ] {
            XCTAssertEqual(layout.keyLabelScale, 1, "\(layout.width) pt \(layout.posture) \(layout.orientation)")
            for style in styles {
                XCTAssertEqual(style.scaled(by: layout.keyLabelScale).size, style.size)
            }
        }
    }
}

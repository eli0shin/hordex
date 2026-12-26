import CoreText
import UIKit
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

    /// Folded and turned, every key as Apple's in Eli's screenshots of its capitals, 123 and #+=
    /// pages (iOS 27.3, the 678 × 466 pt screen): x, width and top on the screen, with the Hex key
    /// in the dictation key's place. iOS ends the keyboard's view 450 pt down.
    func testTurnedCoverKeysAreApples() {
        typealias Key = (kind: KeyKind, x: CGFloat, width: CGFloat, top: CGFloat)
        let rowFour: [Key] = [
            (.globe, 132.7, 45.5, 412.7), (.emoji, 185, 45.5, 412.7), (.space, 237.7, 229, 412.7),
            (.hex, 473.7, 45.5, 412.7), (.returnKey, 526.3, 71.7, 412.7), (.delete, 536.7, 61.3, 370.7),
        ]
        let punctuation: [Key] = [
            (.character("."), 158.7, 66.5, 370.7), (.character("?"), 305.7, 66.5, 370.7), (.character("'"), 452.7, 66.5, 370.7),
        ]
        let pages: [(KeyboardLayer, [Key])] = [
            (.letters, [
                (.character("q"), 80, 45.5, 286), (.character("p"), 552.7, 45.5, 286),
                (.character("a"), 106.3, 45.5, 328.3), (.character("l"), 526.3, 45.5, 328.3),
                (.shift, 80, 61.3, 370.7), (.character("z"), 158.7, 45.5, 370.7), (.character("m"), 473.7, 45.5, 370.7),
                (.layerSwitch(.numbers), 80, 45.5, 412.7),
            ]),
            (.numbers, punctuation + [
                (.character("1"), 80, 45.5, 286), (.character("0"), 552.7, 45.5, 286),
                (.character("-"), 80, 45.5, 328.3), (.character("\""), 552.7, 45.5, 328.3),
                (.layerSwitch(.symbols), 80, 61.3, 370.7), (.layerSwitch(.letters), 80, 45.5, 412.7),
            ]),
            (.symbols, punctuation + [
                (.character("["), 80, 45.5, 286), (.character("="), 552.7, 45.5, 286),
                (.character("_"), 80, 45.5, 328.3), (.character("•"), 552.7, 45.5, 328.3),
                (.layerSwitch(.numbers), 80, 61.3, 370.7), (.layerSwitch(.letters), 80, 45.5, 412.7),
            ]),
        ]
        for (width, windowInset) in [(528.0, 75.0), (678, 0)] {
            for (layer, keys) in pages {
                for showsBar in [true, false] {
                    let layout = KeyboardLayout(
                        width: width, orientation: .landscape, layer: layer, showsGlobe: true, showsEmoji: true,
                        posture: .cover, windowInset: windowInset, showsBar: showsBar
                    )
                    let viewTop = 450 - layout.totalHeight
                    for (kind, x, width, top) in keys + rowFour {
                        guard let frame = layout.key(kind)?.frame else { XCTFail("\(layer) has no \(kind)"); continue }
                        XCTAssertEqual(windowInset + frame.minX, x, accuracy: 0.4, "\(layer) \(kind)")
                        XCTAssertEqual(frame.width, width, accuracy: 0.4, "\(layer) \(kind)")
                        XCTAssertEqual(viewTop + frame.minY, top, accuracy: 0.4, "\(layer) \(kind)")
                        XCTAssertEqual(frame.height, 33.3, accuracy: 0.1, "\(layer) \(kind)")
                    }
                }
            }
        }
        // Apple's row 1 starts 13 pt below its keyboard's edge, 7 pt of which iOS draws.
        let noBar = KeyboardLayout(width: 528, orientation: .landscape, showsGlobe: true, posture: .cover, windowInset: 75, showsBar: false)
        XCTAssertEqual(noBar.key(.character("q"))!.frame.minY, 6, accuracy: 0.001)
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

    /// Without a globe the folded screen's 123 runs to z, either way up; everywhere else row 4's
    /// leading keys stay one letter wide from the edge.
    func testOnlyTheFoldedCoverScreenWidensThePageKey() {
        for layout in [
            KeyboardLayout(width: 874, orientation: .landscape, showsEmoji: true),
            KeyboardLayout(width: 655, posture: .unfoldedTall, windowInset: 7),
            KeyboardLayout(width: 402),
        ] {
            XCTAssertNil(layout.metrics.bottomRowLeadColumn, "\(layout.width) pt \(layout.posture)")
        }
        func turned(globe: Bool) -> KeyboardLayout {
            KeyboardLayout(width: 528, orientation: .landscape, showsGlobe: globe, showsEmoji: true, posture: .cover, windowInset: 75)
        }
        // Apple's without a globe (iOS 27.3 simulator): 123 80 pt in and 71.7 wide, then emoji on z.
        let plain = turned(globe: false)
        XCTAssertEqual(75 + plain.key(.layerSwitch(.numbers))!.frame.minX, 80, accuracy: 0.4)
        XCTAssertEqual(plain.key(.layerSwitch(.numbers))!.frame.width, 71.7, accuracy: 0.4)
        XCTAssertEqual(plain.key(.emoji)!.frame.minX, plain.key(.character("z"))!.frame.minX, accuracy: 0.001)

        let landscape = turned(globe: true)
        let page = landscape.key(.layerSwitch(.numbers))!.frame
        let q = landscape.key(.character("q"))!.frame
        let globe = landscape.key(.globe)!.frame
        XCTAssertEqual(page.width, q.width, accuracy: 0.001)
        XCTAssertEqual(globe.minX, q.maxX + landscape.metrics.gap, accuracy: 0.001)
    }

    /// Apple sizes its labels, icons and corners for each of the Duo's screens and for a turned
    /// iPhone, and an iPad keeps its own.
    @MainActor
    func testEachIPhoneScreenHasItsOwnKeyLook() {
        let cover = KeyboardLayout(width: 466, showsGlobe: true, posture: .cover)
        let open = KeyboardLayout(width: 655, posture: .unfoldedTall, windowInset: 7)
        let phone = KeyboardLayout(width: 402)
        XCTAssertEqual(KeyboardKeyLook.of(phone), .phone)
        XCTAssertEqual(KeyboardKeyLook.of(KeyboardLayout(width: 874, orientation: .landscape)), .turned)
        XCTAssertEqual(KeyboardKeyLook.of(cover), .duoClosed)
        let coverTurned = KeyboardLayout(width: 528, orientation: .landscape, showsGlobe: true, posture: .cover, windowInset: 75)
        XCTAssertEqual(KeyboardKeyLook.of(coverTurned), .duoClosedTurned)
        XCTAssertEqual(coverTurned.metrics.cornerRadius, KeyboardMetrics.duoClosedCornerRadius)
        XCTAssertEqual(KeyboardKeyLook.of(open), .duoOpen)
        let joined = KeyboardLayout(width: 801, posture: .unfoldedWide, windowInset: 75, joinsUnfoldedKeyboard: true)
        XCTAssertEqual(KeyboardKeyLook.of(joined), .duoOpenTurned)
        let split = KeyboardLayout(width: 801, posture: .unfoldedWide, windowInset: 75)
        XCTAssertTrue(split.isSplit)
        XCTAssertEqual(KeyboardKeyLook.of(split), .phone, "a half's keys are an iPhone's in size")

        XCTAssertEqual(phone.metrics.cornerRadius, KeyboardMetrics.keyCornerRadius)
        XCTAssertEqual(cover.metrics.cornerRadius, KeyboardMetrics.duoClosedCornerRadius)
        XCTAssertEqual(open.metrics.cornerRadius, KeyboardMetrics.duoOpenCornerRadius)
    }

    /// The Hex mark is one of the row's icons: its lines are a regular SF Symbol's, and with them
    /// it is as tall as the icon's size.
    @MainActor
    func testTheHexMarkIsAsTallAndHeavyAsTheIcons() {
        for (bold, width) in [(false, 1.5), (true, 2.16)] as [(Bool, CGFloat)] {
            let line = HexMarkPath.symbolLineWidth(bold: bold) * 20
            XCTAssertEqual(line, width, accuracy: 0.001)
            XCTAssertEqual(HexMarkPath.size(height: 20, lineWidth: line) * 56 / 64 + line, 20, accuracy: 0.001)
        }
    }

    /// Bold Text makes every label on an iPhone's keys heavier, lowercase less than the rest, as
    /// Apple's keyboard does, and nothing else about its font changes.
    @MainActor
    func testBoldTextMakesTheKeyLabelsHeavier() {
        func axes(_ font: UIFont) -> [Int: Double] { CTFontCopyVariation(font) as? [Int: Double] ?? [:] }
        let weight = 0x7767_6874
        for (axis, gain) in [
            (.lowercase, 100), (.popup, 105), (.capital, 215), (.symbol, 215), (.numbersKey, 215), (.spaceCode, 215),
        ] as [(KeyboardKeyPlaneView.LabelStyle.Axes, Double)] {
            var regular = axes(axis.font(size: 20, bold: false)), bold = axes(axis.font(size: 20, bold: true))
            XCTAssertEqual(bold[weight, default: 0] - regular[weight, default: 0], gain, accuracy: 1)
            regular[weight] = nil
            bold[weight] = nil
            XCTAssertEqual(regular, bold)
        }
    }

    /// A held letter's menu on an iPhone, as Apple's measures (iOS 27.3): the selected option's
    /// grey fills its cell, 10 pt in from the pill all round, taller on the Duo. An iPad keeps its own.
    @MainActor
    func testTheAccentMenuIsShapedAsApples() throws {
        func menu(_ layout: KeyboardLayout) throws -> AccentMenu {
            let target = FixtureTextTarget()
            let engine = FullKeyboardEngine(suggestionExecution: .immediate, target: target)
            engine.performBatchUpdates {
                engine.posture = layout.posture
                engine.width = layout.width
            }
            let key = try XCTUnwrap(engine.layout.key(.character("g")))
            engine.touchBegan(id: 1, at: CGPoint(x: key.frame.midX, y: key.frame.midY))
            XCTAssertTrue(engine.openAccentMenuIfEligible(forTouch: 1))
            return try XCTUnwrap(engine.activeAccentMenu)
        }
        for (layout, height) in [
            (KeyboardLayout(width: 402), 47.67), (KeyboardLayout(width: 466, posture: .cover), 50.67),
        ] as [(KeyboardLayout, CGFloat)] {
            let menu = try menu(layout)
            let cell = menu.cellFrames[menu.selectedIndex]
            XCTAssertEqual(cell.height, height, accuracy: 0.01)
            XCTAssertEqual(cell.width, menu.keyFrame.width + 4, accuracy: 0.01)
            XCTAssertEqual(menu.bubbleFrame.height, height + 20, accuracy: 0.01)
            XCTAssertEqual(menu.cellFrames[0].minX - menu.bubbleFrame.minX, 10, accuracy: 0.01)
            XCTAssertEqual(menu.shape.highlightInset, 0)
            XCTAssertEqual(menu.shape.cornerRadius - menu.shape.padding, menu.shape.highlightRadius)
        }
        XCTAssertEqual(AccentMenu.Shape.pad.cellHeight, 47)
    }
}

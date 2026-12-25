import UIKit
import XCTest
@testable import HEX

/// Key flicks on a docked iPad (`KeyboardFlicks`), through the key plane with Swipe typing on, as
/// a finger's touches reach them.
extension FullKeyboardEngineTests {
    private static let docked: [(width: CGFloat, pad: KeyboardPadPlacement)] = [
        (744, .docked(.mini)), (1133, .docked(.mini)), (834, .docked(.medium)), (1024, .docked(.large)),
    ]

    private func pull(_ key: KeyboardKey, from y: CGFloat, by distance: CGFloat, step: CGFloat, on plane: KeyboardKeyPlaneView) {
        let start = CGPoint(x: key.frame.midX, y: y)
        plane.began(id: 1, sample: sample(start))
        for dy in stride(from: step, to: distance, by: step) {
            plane.moved(id: 1, sample: sample(CGPoint(x: start.x, y: y + dy)))
        }
        let end = CGPoint(x: start.x, y: y + distance)
        plane.moved(id: 1, sample: sample(end))
        plane.ended(id: 1, sample: sample(end))
    }

    /// Eli, on an iPad: "swiping down on a key doesnt activate it". Every docked key that shows a
    /// second symbol types it when pulled down, the two-symbol keys (, and ! then . and ?) too,
    /// wherever on the key the finger goes down, however far it goes past half way (over the space
    /// bar from row 3) and however fast (a pull seen in one move is no swipe).
    func testEveryDockedIPadKeyThatShowsASymbolTypesItPulledDown() throws {
        let (field, plane) = try swipeKeyboard()
        plane.engine.autocorrect.isEnabled = false
        for (width, pad) in Self.docked {
            plane.engine.width = width
            plane.engine.pad = pad
            for (language, layer) in [(KeyboardLanguage.english, KeyboardLayer.letters), (.english, .numbers), (.french, .letters)] {
                plane.engine.language = language
                plane.engine.layerState.switchTo(layer)
                plane.engine.rebuildLayout()
                let keys = plane.engine.layout.keys.filter { $0.shifted != nil || $0.flick != nil }
                XCTAssertGreaterThan(keys.count, 15)
                for key in keys {
                    let symbol = key.shifted ?? key.flick
                    for y in [key.frame.minY + 4, key.frame.midY, key.frame.maxY - 4] {
                        for (distance, step) in [(CGFloat(24), CGFloat(3)), (48, 12), (90, 90)] {
                            plane.engine.layerState.switchTo(layer)
                            plane.engine.rebuildLayout()
                            while field.hasText { field.deleteBackward() }
                            pull(key, from: y, by: distance, step: step, on: plane)
                            XCTAssertEqual(field.text, symbol, "\(pad) \(language) \(layer) \(key.label) from \(y - key.frame.minY) by \(distance) in steps of \(step)")
                        }
                    }
                }
            }
        }
    }

    /// A two-symbol key pulled a little, or pulled and taken back, types its lower symbol, and so
    /// does a full pull with Settings › Keyboard › Key flicks off. A quick pull counts to where the
    /// finger lifts, past its last move.
    func testATwoSymbolKeyPulledHalfWayTypesItsLowerSymbol() throws {
        engine.width = 744
        engine.pad = .docked(.mini)
        engine.autocorrect.isEnabled = false
        defer { KeyboardFlicks.isEnabled = true }
        let period = try XCTUnwrap(engine.layout.key(.character(".")))
        let start = CGPoint(x: period.frame.midX, y: period.frame.midY)
        func pull(_ moves: [CGFloat], lift: CGFloat) {
            engine.touchBegan(id: 1, at: start)
            for dy in moves { engine.touchMoved(id: 1, to: CGPoint(x: start.x, y: start.y + dy)) }
            engine.touchEnded(id: 1, at: CGPoint(x: start.x, y: start.y + lift))
        }
        pull([6, 12], lift: 12)
        XCTAssertEqual(target.text, ".")
        pull([10, 30, 2], lift: 2)
        XCTAssertEqual(target.text, "..")
        pull([10], lift: 40)
        XCTAssertEqual(target.text, "..?")
        KeyboardFlicks.isEnabled = false
        pull([10, 30], lift: 30)
        XCTAssertEqual(target.text.last, ".", "Settings › Keyboard › Key flicks off")
    }
}

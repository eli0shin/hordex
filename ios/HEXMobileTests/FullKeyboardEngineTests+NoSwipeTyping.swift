import UIKit
import XCTest
@testable import HEX

/// Hordex has no swipe typing, on iPhone and iPad, whatever Hex's settings hold on the device.
extension FullKeyboardEngineTests {
    /// The keyboard as the app builds it, with every swipe setting saved as on.
    private func keyboardWithSwipesSaved(pad: KeyboardPadPlacement?, width: CGFloat) throws -> (FullKeyboardView, FixtureTextTarget) {
        let shared = try XCTUnwrap(KeyboardBridge.sharedDefaults)
        for key in ["experiments.swipeTyping", "experiments.swipeMoreLanguages"] {
            let was = shared.object(forKey: key) as? Bool
            addTeardownBlock { KeyboardBridge.sharedDefaults?.set(was, forKey: key) }
            shared.set(true, forKey: key)
        }
        let field = FixtureTextTarget()
        field.autocapitalizationType = UITextAutocapitalizationType.none
        let view = FullKeyboardView(model: KeyboardViewModel(), target: field)
        view.languageOverride = .english
        view.engine.pad = pad
        view.engine.width = width
        view.engine.configureForField()
        view.syncSettings()
        return (view, field)
    }

    private static let screens: [(name: String, pad: KeyboardPadPlacement?, width: CGFloat)] = [
        ("iPhone", nil, 402), ("iPad", .docked(.mini), 744),
    ]

    func testNoLanguageSwipesWhateverIsSaved() throws {
        for screen in Self.screens {
            let (view, _) = try keyboardWithSwipesSaved(pad: screen.pad, width: screen.width)
            for language in KeyboardLanguage.allCases {
                view.languageOverride = language
                view.syncSettings()
                XCTAssertNil(view.plane.swipe, "\(screen.name) \(language.rawValue)")
            }
        }
    }

    /// A finger drawn through a word's letters types the one it lifts from, as on any slide.
    func testAFingerDrawnThroughAWordTypesNoWord() throws {
        for screen in Self.screens {
            let (view, field) = try keyboardWithSwipesSaved(pad: screen.pad, width: screen.width)
            swipe("hello", on: view.plane, lift: false)
            XCTAssertFalse(view.engine.isSwiping, screen.name)
            XCTAssertNil(view.engine.swipePreview, screen.name)
            let end = try XCTUnwrap(view.engine.layout.key(.character("o"))).frame
            view.plane.ended(id: 50, sample: sample(CGPoint(x: end.midX, y: end.midY)))
            XCTAssertEqual(field.text, "o", screen.name)
        }
    }

    /// A touch that slides off its key a little, slowly enough not to be a fast roll, types the
    /// key it went down on: every letter, to either side.
    func testATouchThatSlidesALittleTypesItsKey() throws {
        for screen in Self.screens {
            let (view, field) = try keyboardWithSwipesSaved(pad: screen.pad, width: screen.width)
            let plane = view.plane
            for letter in "qwertyuiopasdfghjklzxcvbnm" {
                let key = try XCTUnwrap(view.engine.layout.key(.character(String(letter))))
                for end in [key.hitFrame.minX - 10, key.hitFrame.maxX + 10] {
                    while field.hasText { field.deleteBackward() }
                    view.engine.configureForField()
                    let start = CGPoint(x: key.frame.midX, y: key.frame.midY)
                    plane.began(id: 1, sample: TypingLogTouchSample(point: start, timestamp: 1))
                    for step in 1...5 {
                        let x = start.x + (end - start.x) * CGFloat(step) / 5
                        plane.moved(id: 1, sample: TypingLogTouchSample(point: CGPoint(x: x, y: start.y), timestamp: 1 + Double(step) * 0.05))
                    }
                    plane.ended(id: 1, sample: TypingLogTouchSample(point: CGPoint(x: end, y: start.y), timestamp: 1.3))
                    XCTAssertEqual(field.text, String(letter), "\(screen.name) \(letter) to \(end)")
                }
            }
        }
    }
}

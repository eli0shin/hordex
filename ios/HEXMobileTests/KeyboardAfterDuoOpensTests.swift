import UIKit
import XCTest
@testable import HEX

/// The keyboard on an iPhone Duo just opened or closed, where iOS may leave its window on the
/// other screen. On the closed one's, 461 pt wide, iOS puts every touch-down right of it on its
/// last pixel, and the finger's next sample 8.3 ms later is where it is (`TouchDownQueue`).
@MainActor
final class KeyboardAfterDuoOpensTests: XCTestCase {
    private final class NoChecker: TextChecking {
        func isWordValid(_ word: String) -> Bool { true }
        func guesses(for word: String) -> [String] { [] }
        func completions(for prefix: String) -> [String] { [] }
        func useLanguage(_ code: String) {}
    }

    private let edge: CGFloat = 461 - 1.0 / 3
    private var now: TimeInterval = 100
    private var target = FixtureTextTarget()
    private var view: FullKeyboardView!
    private var pressed: [KeyKind] = []
    private var scheduled: [(due: TimeInterval, work: @MainActor () -> Void)] = []

    private func open(screen: CGFloat = 461, keyboard: CGFloat = 655, posture: KeyboardPosture = .unfoldedTall, text: String = "") {
        target = FixtureTextTarget()
        target.autocapitalizationType = .none
        target.autocorrectionType = .no
        target.insertText(text)
        let defaults = UserDefaults(suiteName: "AfterDuoOpens-\(UUID().uuidString)")!
        let autocorrect = AutocorrectEngine(checker: NoChecker(), learnedWords: LearnedWordsStore(defaults: defaults))
        view = FullKeyboardView(model: KeyboardViewModel(), target: target, autocorrect: autocorrect)
        view.languageOverride = .english
        view.orientationOverride = .portrait
        view.engine.posture = posture
        view.engine.windowInset = 7
        view.frame = CGRect(x: 0, y: 0, width: keyboard, height: view.preferredHeight)
        view.layoutIfNeeded()
        view.engine.shift.reset()
        let plane = view.plane
        plane.screenWidth = { screen }
        pressed = []
        plane.onKeyDown = { [unowned self] in self.pressed.append($0) }
        scheduled = []
        plane.touchDowns.clock = { [unowned self] in self.now }
        plane.touchDowns.schedule = { [unowned self] in self.scheduled.append((self.now + $0, $1)) }
    }

    private func pass(_ seconds: TimeInterval) {
        now += seconds
        let due = scheduled.filter { $0.due <= now }
        scheduled.removeAll { $0.due <= now }
        due.forEach { $0.work() }
    }

    private func centre(_ kind: KeyKind) throws -> CGPoint {
        let frame = try XCTUnwrap(view.engine.layout.key(kind)).frame
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private func touch(_ phase: TypingLogTouchPhase, _ id: Int, _ point: CGPoint) {
        view.plane.receive(phase, id: id, sample: TypingLogTouchSample(point: point, timestamp: now))
    }

    /// Where iOS says a finger went down.
    private func moved(_ point: CGPoint) -> CGPoint {
        point.x >= 461 ? CGPoint(x: edge, y: point.y - 1.0 / 3) : point
    }

    private func tap(_ kind: KeyKind, id: Int) throws {
        let point = try centre(kind)
        touch(.began, id, moved(point))
        pass(0.0083)
        if moved(point) != point { touch(.moved, id, point) }
        pass(0.06)
        touch(.ended, id, point)
        pass(0.05)
    }

    func testEveryTapTypesTheKeyUnderTheFingerFromTheFirst() throws {
        open()
        for (id, letter) in "powqlkazmn".enumerated() { try tap(.character(String(letter)), id: id) }
        XCTAssertEqual(target.documentContextBeforeInput, "powqlkazmn")
        XCTAssertEqual(pressed, "powqlkazmn".map { .character(String($0)) })
        try tap(.delete, id: 20)
        try tap(.delete, id: 21)
        XCTAssertEqual(target.documentContextBeforeInput, "powqlkaz")
    }

    func testNothingIsPressedUntilTheRealKeyIsKnown() throws {
        open(text: "abc")
        let delete = try centre(.delete)
        XCTAssertNotEqual(view.engine.layout.hitTest(moved(delete))?.kind, .delete)
        touch(.began, 1, moved(delete))
        XCTAssertTrue(view.engine.pressedKinds.isEmpty)
        XCTAssertTrue(pressed.isEmpty)
        XCTAssertEqual(target.documentContextBeforeInput, "abc")
        pass(0.0083)
        touch(.moved, 1, delete)
        XCTAssertEqual(view.engine.pressedKinds, [.delete], "held on delete, whose repeat starts from here")
        XCTAssertEqual(pressed, [.delete])
        XCTAssertEqual(target.documentContextBeforeInput, "ab")
        touch(.ended, 1, delete)
        XCTAssertTrue(view.engine.pressedKinds.isEmpty)
    }

    func testAHeldLetterStartsAtItsOwnKey() throws {
        open()
        let o = try centre(.character("o"))
        touch(.began, 1, moved(o))
        pass(0.0083)
        touch(.moved, 1, o)
        XCTAssertEqual(view.engine.touches[1]?.startPoint, o)
        XCTAssertTrue(view.engine.openAccentMenuIfEligible(forTouch: 1))
        XCTAssertEqual(view.engine.activeAccentMenu?.keyFrame, view.engine.layout.key(.character("o"))?.frame)
    }

    func testTapsKeepTheirOrderWhenOnlyTheFirstWaits() throws {
        open()
        let p = try centre(.character("p")), a = try centre(.character("a"))
        touch(.began, 1, moved(p))
        pass(0.003)
        touch(.began, 2, a)
        XCTAssertTrue(pressed.isEmpty, "a waits behind the first")
        pass(0.0053)
        touch(.moved, 1, p)
        XCTAssertEqual(pressed, [.character("p"), .character("a")])
        touch(.ended, 2, a)
        touch(.ended, 1, p)
        XCTAssertEqual(target.documentContextBeforeInput, "pa")
    }

    func testASecondTapDoneWhileTheFirstWaitsStillComesSecond() throws {
        open()
        let p = try centre(.character("p")), a = try centre(.character("a")), l = try centre(.character("l"))
        touch(.began, 1, moved(p))
        touch(.began, 2, a)
        touch(.ended, 2, a)
        touch(.began, 3, moved(l))
        XCTAssertTrue(pressed.isEmpty)
        touch(.ended, 1, p)
        touch(.ended, 3, l)
        XCTAssertEqual(target.documentContextBeforeInput, "pal")
    }

    func testAFingerReallyOnThatPixelTypesAfterAMoment() throws {
        open()
        let point = CGPoint(x: edge, y: try centre(.character("n")).y)
        let key = try XCTUnwrap(view.engine.layout.hitTest(point)?.character)
        touch(.began, 1, point)
        pass(0.02)
        XCTAssertTrue(pressed.isEmpty)
        pass(0.01)
        XCTAssertEqual(pressed, [.character(key)])
        touch(.ended, 1, point)
        XCTAssertEqual(target.documentContextBeforeInput, key)
    }

    func testABusyMainThreadDoesNotGiveUpBeforeTheSampleIsRead() throws {
        open(text: "abc")
        let delete = try centre(.delete)
        touch(.began, 1, moved(delete))
        pass(0.2)
        XCTAssertTrue(pressed.isEmpty)
        touch(.moved, 1, delete)
        pass(0.2)
        XCTAssertEqual(pressed, [.delete])
    }

    func testATouchIOSTakesAwayWhileItWaitsTypesNothing() throws {
        open(text: "abc")
        let delete = try centre(.delete), a = try centre(.character("a"))
        touch(.began, 1, moved(delete))
        touch(.began, 2, a)
        touch(.cancelled, 1, delete)
        touch(.ended, 2, a)
        XCTAssertEqual(target.documentContextBeforeInput, "abca")
        touch(.began, 3, moved(delete))
        view.plane.cancelAllTouches()
        pass(0.03)
        XCTAssertEqual(target.documentContextBeforeInput, "abca")
    }

    /// The Hex key and ✓ are views of their own, right of the closed screen, so iOS gives them none
    /// of the touch: the keys and the recording row hand them their taps.
    func testTheHexKeyStartsADictationAndTheCheckmarkFinishesIt() throws {
        open()
        let t0 = 10_000.0
        let model = view.model
        model.configureFixture(snapshot: KeyboardSnapshot(state: .ready, heartbeat: t0, expiresAt: t0 + 900), now: t0)
        XCTAssertEqual(model.route, .warm)
        var starts = 0, stops = 0
        model.onDictateTap = { starts += 1 }
        model.onStopTap = { stops += 1 }
        let hex = try centre(.hex)
        XCTAssertGreaterThan(hex.x, 461)
        touch(.began, 1, moved(hex))
        touch(.moved, 1, hex)
        XCTAssertTrue(view.hexKey.isHighlighted)
        XCTAssertEqual(starts, 0)
        touch(.ended, 1, hex)
        XCTAssertFalse(view.hexKey.isHighlighted)
        XCTAssertEqual(starts, 1)
        XCTAssertTrue(pressed.isEmpty)

        model.configureFixture(
            snapshot: KeyboardSnapshot(state: .recording, heartbeat: t0, expiresAt: t0 + 900, recordingStartedAt: t0 - 1, audioLevel: 0.4, jobID: "live"),
            now: t0
        )
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        view.layoutIfNeeded()
        let panel = try XCTUnwrap(view.recordingPanel)
        panel.layoutIfNeeded()
        let done = try XCTUnwrap(panel.subviews.compactMap { $0 as? PanelKeyButton }.first { $0.accessibilityLabel == "Done" })
        XCTAssertGreaterThan(done.frame.minX, 461)
        let down = CGPoint(x: edge, y: done.center.y)
        XCTAssertTrue(panel.buttonlessTouch(.began, at: down))
        XCTAssertTrue(panel.buttonlessTouch(.moved, at: done.center))
        XCTAssertTrue(done.isHighlighted)
        XCTAssertEqual(stops, 0)
        XCTAssertTrue(panel.buttonlessTouch(.ended, at: done.center))
        XCTAssertFalse(done.isHighlighted)
        XCTAssertEqual(stops, 1)
        // On the dots, and let go off ✓, nothing happens.
        XCTAssertFalse(panel.buttonlessTouch(.began, at: CGPoint(x: 300, y: done.center.y)))
        XCTAssertFalse(panel.buttonlessTouch(.ended, at: done.center))
        XCTAssertTrue(panel.buttonlessTouch(.began, at: down))
        XCTAssertTrue(panel.buttonlessTouch(.ended, at: CGPoint(x: 300, y: done.center.y)))
        XCTAssertEqual(stops, 1)
    }

    /// The emoji panel hides the keys. Its delete is right of the closed screen, and iOS puts the
    /// touch-down over the categories.
    func testTheEmojiPanelsDeleteDeletesAndItsCategoriesOpenWhereTheFingerIs() throws {
        open(text: "abc")
        view.openEmojiPanel()
        let panel = try XCTUnwrap(view.emojiPanel)
        panel.layoutIfNeeded()
        let delete = try XCTUnwrap(panel.subviews.compactMap { $0 as? PanelKeyButton }.first { $0.accessibilityLabel == "Delete" })
        let bar = try XCTUnwrap(panel.subviews.compactMap { $0 as? EmojiCategoryBar }.first)
        XCTAssertGreaterThan(delete.frame.minX, 461)
        XCTAssertGreaterThan(bar.frame.maxX, 470)
        let selected = bar.selected
        let down = CGPoint(x: edge, y: delete.center.y)
        XCTAssertTrue(panel.hitTest(down, with: nil) === panel, "the panel finds out where the finger is")

        panel.receive(.began, at: down, time: now)
        XCTAssertFalse(delete.isHighlighted)
        XCTAssertEqual(target.documentContextBeforeInput, "abc")
        panel.receive(.moved, at: delete.center, time: now + 0.0083)
        XCTAssertTrue(delete.isHighlighted)
        XCTAssertEqual(target.documentContextBeforeInput, "ab")
        panel.receive(.ended, at: delete.center, time: now + 0.08)
        XCTAssertFalse(delete.isHighlighted)
        XCTAssertEqual(target.documentContextBeforeInput, "ab")
        XCTAssertEqual(bar.selected, selected)

        // The last category, right of the screen too: a tap opens it, with no slide.
        var opened: [Int] = [], scrubbed = 0
        bar.onSelect = { opened.append($0) }
        bar.onScrub = { _, _ in scrubbed += 1 }
        let last = CGPoint(x: bar.frame.maxX - 4, y: bar.center.y)
        XCTAssertGreaterThan(last.x, 461)
        panel.receive(.began, at: down, time: now)
        panel.receive(.moved, at: last, time: now + 0.0083)
        panel.receive(.ended, at: last, time: now + 0.08)
        XCTAssertEqual(opened, [bar.slot(atX: bar.bounds.maxX - 4).index])
        XCTAssertEqual(scrubbed, 0)
        XCTAssertEqual(target.documentContextBeforeInput, "ab")

        // Elsewhere, and with the right screen, the keys and the bar take their own touches.
        XCTAssertTrue(panel.hitTest(CGPoint(x: 300, y: bar.center.y), with: nil) === bar)
        view.plane.screenWidth = { 669 }
        XCTAssertTrue(panel.hitTest(down, with: nil) === bar)
    }

    /// With the right screen, and after closing (a screen wider than the keyboard moves no
    /// touches), a touch-down on any pixel presses its key at once.
    func testNothingWaitsOtherwise() throws {
        for (screen, keyboard, posture) in [(669.0, 655.0, KeyboardPosture.unfoldedTall), (461, 447, .cover), (669, 447, .cover)] {
            open(screen: screen, keyboard: keyboard, posture: posture)
            for x in stride(from: 20.0, to: keyboard - 20, by: 1.0 / 3) {
                let point = CGPoint(x: x, y: try centre(.character("g")).y)
                XCTAssertFalse(view.plane.mayBeMoved(point), "\(x) on \(keyboard) of \(screen)")
            }
            for (id, letter) in "pqmz".enumerated() {
                let point = try centre(.character(String(letter)))
                touch(.began, id, point)
                XCTAssertEqual(pressed.count, id + 1)
                touch(.ended, id, point)
            }
            XCTAssertEqual(target.documentContextBeforeInput, "pqmz")
            XCTAssertTrue(scheduled.isEmpty)
        }
    }

    // MARK: - Key sizes

    func testAnOpenKeyboardOnTheClosedScreenHasTheOpenPhonesKeys() {
        func screen(_ reported: CGSize, _ keyboard: CGSize) -> CGSize { KeyboardPosture.screenSize(reported: reported, keyboard: keyboard) }
        let closed = CGSize(width: 461, height: 678), turned = CGSize(width: 678, height: 461)
        let tall = CGSize(width: 669, height: 951), wide = CGSize(width: 951, height: 669)
        for reported in [closed, turned, CGSize(width: 466, height: 678)] {
            XCTAssertEqual(screen(reported, CGSize(width: 655, height: 288)), tall)
            XCTAssertEqual(screen(reported, CGSize(width: 801, height: 220)), wide)
        }
        // Closed, turning over, and iOS's stand-in as big as the screen.
        for keyboard in [CGSize(width: 447, height: 233), CGSize(width: 528, height: 220), closed, turned] {
            XCTAssertEqual(screen(closed, keyboard), closed)
            XCTAssertEqual(screen(turned, keyboard), turned)
        }
        // The open screen is taken as it is, whatever the keyboard's size.
        for keyboard in [CGSize(width: 655, height: 252), CGSize(width: 801, height: 220), CGSize(width: 447, height: 233), closed] {
            XCTAssertEqual(screen(tall, keyboard), tall)
            XCTAssertEqual(screen(wide, keyboard), wide)
        }
    }
}

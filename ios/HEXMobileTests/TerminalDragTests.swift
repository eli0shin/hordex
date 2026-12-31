import UIKit
import XCTest
@testable import HEX

/// Settings › Labs › Two-thumb selection, with text selected in Horde's terminal: the thumbs move
/// that selection's ends, by messages Horde catches.
@MainActor
final class TerminalDragTests: XCTestCase {
    private var target: HordeTarget!
    private var engine: FullKeyboardEngine!
    private var plane: KeyboardKeyPlaneView!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suiteName = "TerminalDragTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        target = HordeTarget()
        target.autocapitalizationType = UITextAutocapitalizationType.none
        target.textContentType = Self.promptSelection
        engine = FullKeyboardEngine(
            suggestionExecution: .immediate, target: target,
            autocorrect: AutocorrectEngine(learnedWords: LearnedWordsStore(defaults: defaults))
        )
        target.engine = engine
        engine.width = 393
        engine.clock = { 100 }
        engine.configureForField()
        engine.trackpadSelectionState.enabled = true
        engine.trackpadSelectionState.nextTerminalDrag = 4821
        plane = KeyboardKeyPlaneView(engine: engine)
    }

    override func tearDown() async throws {
        plane.cancelAllTouches()
        defaults.removePersistentDomain(forName: suiteName)
    }

    // MARK: - The shared examples

    private struct Examples: Decodable {
        struct Name: Decodable { let name: String, prompt: Bool, selection: Bool }
        struct Message: Decodable { let what: String, drag: Int, thumbs: Int, start: [Int], end: [Int], text: String }
        let version: Int
        let names: [Name]
        let messages: [Message]
    }

    /// The same file is in Horde, whose tests read what these write.
    private func examples() throws -> Examples {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "hordex-protocol-v1", withExtension: "json"))
        return try JSONDecoder().decode(Examples.self, from: Data(contentsOf: url))
    }

    func testMessagesAreTheSharedExamples() throws {
        let examples = try examples()
        XCTAssertEqual(examples.version, HordeSelectionProtocol.version)
        XCTAssertFalse(examples.messages.isEmpty)
        func points(_ tenths: [Int]) -> CGVector { CGVector(dx: CGFloat(tenths[0]) / 10, dy: CGFloat(tenths[1]) / 10) }
        for example in examples.messages {
            let message = TerminalDragMessage(
                drag: example.drag, thumbs: .init(rawValue: example.thumbs), start: points(example.start), end: points(example.end)
            )
            XCTAssertEqual(message.text, example.text, example.what)
        }
    }

    func testNamesAreTheSharedExamples() throws {
        for example in try examples().names {
            let field = try XCTUnwrap(HordeField(contentType: example.name))
            XCTAssertEqual(field.isPrompt, example.prompt, example.name)
            XCTAssertEqual(field.hasTerminalSelection, example.selection, example.name)
        }
    }

    func testAnUnknownWordInTheNameIsLeftOut() throws {
        let field = try XCTUnwrap(HordeField(contentType: "com.eli0shin.horde.prompt.selection.v2"))
        XCTAssertTrue(field.isPrompt)
        XCTAssertTrue(field.hasTerminalSelection)
        XCTAssertNil(HordeField(contentType: "com.eli0shin.hordex.selection"))
        XCTAssertNil(HordeField(contentType: "username"))
        XCTAssertNil(HordeField(contentType: nil))
    }

    func testASelectionIsTheSameFieldInATypingLog() {
        func traits(_ type: String?) -> TypingLogTraits {
            var traits = TypingLogTraits()
            traits.textContentType = type
            return traits
        }
        let prompt = "com.eli0shin.horde.prompt"
        XCTAssertFalse(traits(prompt).isOtherField(than: traits(prompt + ".selection")))
        XCTAssertFalse(traits(nil).isOtherField(than: traits("com.eli0shin.horde.selection")))
        XCTAssertTrue(traits(nil).isOtherField(than: traits(prompt + ".selection")))
    }

    // MARK: - The drag

    func testOneThumbSaysNothingAndTypesNothing() {
        target.insertText("fix it")
        holdSpace()
        XCTAssertTrue(engine.isTerminalDragActive)
        XCTAssertFalse(engine.isTrackpadActive)
        engine.touchMoved(id: 1, to: CGPoint(x: space.x - 60, y: space.y))
        engine.sendTerminalDrag()
        engine.touchEnded(id: 1, at: space)
        XCTAssertFalse(engine.isTerminalDragActive)
        XCTAssertEqual(target.messages, [])
        XCTAssertEqual(target.text, "fix it")
        XCTAssertEqual(target.cursorIndex, 6)
    }

    func testEachThumbMovesItsEnd() {
        holdSpace()
        engine.touchBegan(id: 2, at: letterA)
        move(2, from: letterA, dx: -12, dy: -16.6)
        move(1, from: space, dx: 21.2, dy: 0.4)
        engine.touchEnded(id: 2, at: .zero)
        engine.touchEnded(id: 1, at: .zero)
        XCTAssertEqual(target.sent, [
            "1;4821;3;0;0;0;0",
            "1;4821;3;-120;-166;0;0",
            "1;4821;3;-120;-166;212;0",
            "1;4821;2;-120;-166;212;0",
            "1;4821;0;-120;-166;212;0",
        ])
        XCTAssertNil(engine.selectionPresentation, "the terminal shows the selection, not the strip")
        XCTAssertEqual(target.text, "")
    }

    func testTheThumbFurtherLeftHasTheStartWhicheverLandedFirst() {
        holdSpace()
        engine.touchBegan(id: 2, at: CGPoint(x: space.x + 90, y: letterA.y))
        move(1, from: space, dx: -10, dy: 0)
        XCTAssertEqual(target.sent.last, "1;4821;3;-100;0;0;0")
    }

    /// Either thumb swinging sideways also goes 24 pt down and back up, as on the space bar alone.
    func testAThumbsArcStaysOnItsLine() {
        holdSpace()
        engine.touchBegan(id: 2, at: letterA)
        for (id, from) in [(1, space), (2, letterA)] {
            for swing in 0..<4 {
                for step in 1...60 {
                    let along = CGFloat(swing.isMultiple(of: 2) ? step : 60 - step)
                    move(id, from: from, dx: along, dy: 0.4 * along)
                }
            }
        }
        for message in target.sent {
            let fields = message.split(separator: ";").compactMap { Int($0) }
            XCTAssertLessThan(abs(fields[4]), 50, "the start: \(message)")
            XCTAssertLessThan(abs(fields[6]), 50, "the end: \(message)")
        }
    }

    func testEitherThumbGoesUpAndBackDownHoweverSlowly() {
        holdSpace()
        engine.touchBegan(id: 2, at: letterA)
        for (id, from, field) in [(1, space, 6), (2, letterA, 4)] {
            let slow = (1...180).map { step in
                CGPoint(x: (Double(step) * 0.5).rounded() / 3, y: -(Double(step) * 0.8).rounded() / 3)
            }
            for finger in slow { move(id, from: from, dx: finger.x, dy: finger.y) }
            func upOrDown() -> Int { target.sent.last!.split(separator: ";").compactMap { Int($0) }[field] }
            XCTAssertEqual(upOrDown(), -480, "up 48 pt")
            for finger in slow.dropLast().reversed() { move(id, from: from, dx: finger.x, dy: finger.y) }
            move(id, from: from, dx: 0, dy: 0)
            XCTAssertEqual(upOrDown(), 0, "and back")
        }
    }

    /// A thumb that went up or down often stops just by a line's edge, where its drift as it turns
    /// would take its end back over.
    func testAThumbsTurnToGoAlongStaysOnItsLine() {
        holdSpace()
        engine.touchBegan(id: 2, at: letterA)
        func upOrDown(_ field: Int) -> Int { target.sent.last!.split(separator: ";").compactMap { Int($0) }[field] }
        for (id, from, field) in [(1, space, 6), (2, letterA, 4)] {
            var finger = CGPoint.zero
            func slide(_ dx: Double, _ dy: Double) {
                finger = CGPoint(x: finger.x + dx, y: finger.y + dy)
                move(id, from: from, dx: finger.x, dy: finger.y)
            }
            for way in [-1.0, 1] {
                for (side, drift) in [(-1.0, -0.4), (-1, 0.4), (1, -0.4), (1, 0.4)] {
                    for _ in 0..<40 { slide(0, way * 0.5) }
                    let turned = upOrDown(field)
                    for _ in 0..<50 { slide(side * 0.5, drift * 0.5) }
                    XCTAssertLessThan(abs(upOrDown(field) - turned), 10, "\(way), then \(side) drifting \(drift)")
                }
            }
        }
    }

    func testAThumbThatOnlySeemedToTurnLosesNoneOfItsWay() {
        holdSpace()
        engine.touchBegan(id: 2, at: letterA)
        for step in 1...20 { move(1, from: space, dx: 0, dy: -CGFloat(step)) }
        for step in 1...3 { move(1, from: space, dx: CGFloat(step), dy: -20 - 0.5 * CGFloat(step)) }
        XCTAssertEqual(target.sent.last?.hasSuffix(";-200"), true, "it may be turning: \(target.sent.last ?? "")")
        for step in 1...10 { move(1, from: space, dx: 3, dy: -21.5 - CGFloat(step)) }
        XCTAssertEqual(target.sent.last, "1;4821;3;0;0;30;-315")
    }

    func testAThumbThatComesBackTakesItsEndAgain() {
        holdSpace()
        engine.touchBegan(id: 2, at: letterA)
        move(1, from: space, dx: 30, dy: 0)
        engine.touchEnded(id: 1, at: .zero)
        move(2, from: letterA, dx: -5, dy: 0)
        // It lands further left than the thumb that has the start.
        let back = CGPoint(x: letterA.x - 8, y: space.y)
        engine.touchBegan(id: 3, at: back)
        move(3, from: back, dx: 10, dy: 0)
        XCTAssertEqual(target.sent, [
            "1;4821;3;0;0;0;0",
            "1;4821;3;0;0;300;0",
            "1;4821;1;0;0;300;0",
            "1;4821;1;-50;0;300;0",
            "1;4821;3;-50;0;300;0",
            "1;4821;3;-50;0;400;0",
        ])
    }

    func testAThirdFingerDoesNothing() {
        holdSpace()
        engine.touchBegan(id: 2, at: letterA)
        engine.touchBegan(id: 3, at: letterA)
        engine.touchMoved(id: 3, to: space)
        engine.sendTerminalDrag()
        engine.touchEnded(id: 3, at: space)
        XCTAssertEqual(target.sent, ["1;4821;3;0;0;0;0"])
    }

    func testEachDragHasTheNextNumberAndTheyWrap() {
        engine.trackpadSelectionState.nextTerminalDrag = 9999
        for _ in 0..<2 {
            holdSpace()
            engine.touchBegan(id: 2, at: letterA)
            engine.touchEnded(id: 2, at: .zero)
            engine.touchEnded(id: 1, at: .zero)
        }
        XCTAssertEqual(target.sent.filter { $0.hasSuffix(";3;0;0;0;0") }, ["1;9999;3;0;0;0;0", "1;0;3;0;0;0;0"])
    }

    func testAThumbThatStaysStillSendsNothing() {
        holdSpace()
        engine.touchBegan(id: 2, at: letterA)
        engine.sendTerminalDrag()
        engine.sendTerminalDrag()
        XCTAssertEqual(target.messages.count, 1)
    }

    func testTheSelectionGoingStopsTheMessages() {
        holdSpace()
        engine.touchBegan(id: 2, at: letterA)
        target.textContentType = Self.prompt
        move(2, from: letterA, dx: 20, dy: 0)
        target.textContentType = Self.promptSelection
        move(2, from: letterA, dx: 40, dy: 0)
        engine.touchEnded(id: 2, at: .zero)
        engine.touchEnded(id: 1, at: .zero)
        XCTAssertEqual(target.messages.count, 1, "a new selection isn't this drag's")
        XCTAssertFalse(engine.isSelectionActive)
    }

    func testDroppedTouchesEndTheDrag() {
        holdSpace()
        engine.touchBegan(id: 2, at: letterA)
        plane.cancelAllTouches()
        XCTAssertEqual(target.sent.last, "1;4821;0;0;0;0;0")
        XCTAssertFalse(engine.isSelectionActive, "the letters come back")
        tap(letterA)
        XCTAssertEqual(target.text, "a")
    }

    func testAShellsSelectionMovesToo() {
        target.textContentType = UITextContentType(rawValue: "com.eli0shin.horde.selection")
        holdSpace()
        engine.touchBegan(id: 2, at: letterA)
        XCTAssertEqual(target.messages.count, 1)
    }

    // MARK: - Everywhere else

    func testWithNothingSelectedTheGestureIsHordexsOwn() {
        for type in [Self.prompt, nil] {
            target.textContentType = type
            holdSpace()
            XCTAssertTrue(engine.isTrackpadActive)
            engine.touchBegan(id: 2, at: letterA)
            XCTAssertNotNil(engine.trackpadSelectionState.session)
            plane.cancelAllTouches()
        }
        XCTAssertEqual(target.messages, [])
    }

    func testOffOrHoldingSpaceToDictateTheTerminalsSelectionStays() {
        engine.trackpadSelectionState.enabled = false
        holdSpace()
        XCTAssertFalse(engine.isTerminalDragActive)
        plane.cancelAllTouches()
        engine.trackpadSelectionState.enabled = true
        engine.holdSpaceDictates = true
        holdSpace()
        XCTAssertFalse(engine.isTerminalDragActive)
    }

    func testIOSsCopyOfTheMessagesIsNoText() {
        XCTAssertFalse(target.showsTerminalDrag)
        target.keepsMessages = true
        holdSpace()
        engine.touchBegan(id: 2, at: letterA)
        XCTAssertTrue(target.showsTerminalDrag)
        target.textContentType = nil
        XCTAssertFalse(target.showsTerminalDrag, "only Horde's field")
    }

    // MARK: - Both thumbs together

    func testBothThumbsTogetherMoveTheEndsAndTypeNothing() {
        for (first, second) in [(space, letterA), (letterA, space), (space, point(.delete)), (space, point(.shift))] {
            target.messages = []
            target.insertText("x")
            let text = target.text
            began(1, at: first)
            began(2, at: second)
            XCTAssertEqual(target.text, text, "it waits")
            plane.spaceHeld(id: first == space ? 1 : 2)
            XCTAssertTrue(engine.isTerminalDragActive)
            XCTAssertEqual(target.messages.count, 1)
            ended(1, at: first)
            ended(2, at: second)
            XCTAssertEqual(target.text, text)
            XCTAssertFalse(engine.isSelectionActive)
            XCTAssertEqual(engine.shift.state, .off)
        }
    }

    func testBothThumbsTogetherStartFromWhereTheyAre() {
        began(1, at: letterA)
        began(2, at: space)
        plane.moved(id: 1, sample: sample(CGPoint(x: letterA.x + 6, y: letterA.y)))
        plane.spaceHeld(id: 2)
        XCTAssertEqual(target.sent, ["1;4821;3;0;0;0;0"])
        plane.moved(id: 1, sample: sample(CGPoint(x: letterA.x + 9, y: letterA.y)))
        engine.sendTerminalDrag()
        XCTAssertEqual(target.sent.last, "1;4821;3;30;0;0;0")
    }

    func testASecondThumbStartsTheDragThoughTheSpaceBarsSlidPastItsHold() {
        let slid = CGPoint(x: space.x + 12, y: space.y)
        began(1, at: space)
        plane.moved(id: 1, sample: sample(slid))
        plane.cancelAccentTimer(for: 1)
        plane.spaceHeld(id: 1)
        XCTAssertFalse(engine.isTerminalDragActive)
        began(2, at: letterA)
        let waited = expectation(description: "the hold is up")
        DispatchQueue.main.asyncAfter(deadline: .now() + FullKeyboardEngine.trackpadHoldDelay + 0.1) { waited.fulfill() }
        wait(for: [waited], timeout: 5)
        XCTAssertTrue(engine.isTerminalDragActive)
        ended(1, at: slid)
        ended(2, at: letterA)
        XCTAssertEqual(target.text, "")
    }

    func testAThumbThatLiftsEarlyTypesBothInOrder() {
        for liftsFirst in [1, 2] {
            began(1, at: letterA)
            began(2, at: space)
            XCTAssertEqual(target.text, "")
            ended(liftsFirst, at: liftsFirst == 1 ? letterA : space)
            ended(3 - liftsFirst, at: liftsFirst == 1 ? space : letterA)
            XCTAssertEqual(target.text, "a ")
            target.clear()
            began(1, at: space)
            began(2, at: letterA)
            ended(liftsFirst, at: liftsFirst == 1 ? space : letterA)
            ended(3 - liftsFirst, at: liftsFirst == 1 ? letterA : space)
            XCTAssertEqual(target.text, " a")
            target.clear()
        }
        XCTAssertEqual(target.messages, [])
    }

    func testAThirdKeyTypesTheOnesThatWaited() {
        began(1, at: space)
        began(2, at: letterA)
        began(3, at: point(.character("s")))
        ended(1, at: space)
        ended(2, at: letterA)
        ended(3, at: point(.character("s")))
        XCTAssertEqual(target.text, " as")
    }

    func testAKeyTheSystemTakesAwayWhileItWaitsTypesNothing() {
        began(1, at: space)
        began(2, at: letterA)
        plane.cancelled(id: 2, sample: sample(letterA))
        ended(1, at: space)
        XCTAssertEqual(target.text, " ")
    }

    func testWithNothingSelectedNoKeyWaits() {
        target.textContentType = Self.prompt
        began(1, at: letterA)
        began(2, at: space)
        XCTAssertEqual(target.text, "a")
    }

    // MARK: - Helpers

    private static let prompt = UITextContentType(rawValue: "com.eli0shin.horde.prompt")
    private static let promptSelection = UITextContentType(rawValue: "com.eli0shin.horde.prompt.selection")

    private var space: CGPoint { point(.space) }
    private var letterA: CGPoint { point(.character("a")) }

    private func point(_ kind: KeyKind) -> CGPoint {
        let frame = engine.layout.key(kind)!.frame
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private func sample(_ point: CGPoint) -> TypingLogTouchSample { TypingLogTouchSample(point: point, timestamp: 0) }
    private func began(_ id: Int, at point: CGPoint) { plane.began(id: id, sample: sample(point)) }
    private func ended(_ id: Int, at point: CGPoint) { plane.ended(id: id, sample: sample(point)) }

    private func tap(_ point: CGPoint) {
        began(9, at: point)
        ended(9, at: point)
    }

    private func holdSpace() {
        engine.touchBegan(id: 1, at: space)
        engine.holdSpace(forTouch: 1)
    }

    /// Moves a thumb with no time passing, so its speed adds nothing.
    private func move(_ id: Int, from point: CGPoint, dx: CGFloat, dy: CGFloat) {
        engine.touchMoved(id: id, to: CGPoint(x: point.x + dx, y: point.y + dy))
        engine.sendTerminalDrag()
    }
}

/// Horde's text box, which catches the messages.
@MainActor
private final class HordeTarget: FixtureTextTarget {
    var messages: [String] = []
    weak var engine: FullKeyboardEngine?
    /// As iOS does until Horde corrects it.
    var keepsMessages = false

    /// What's between the marks.
    var sent: [String] { messages.map { String($0.dropFirst().dropLast()) } }

    override func insertText(_ inserted: String) {
        guard inserted.first == HordeSelectionProtocol.start else {
            super.insertText(inserted)
            return
        }
        XCTAssertEqual(inserted.last, HordeSelectionProtocol.end)
        messages.append(inserted)
        if keepsMessages { super.insertText(inserted) }
    }

    func clear() {
        while hasText { deleteBackward() }
        engine?.textDidChange()
    }
}

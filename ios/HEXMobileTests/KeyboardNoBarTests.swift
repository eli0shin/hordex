import UIKit
import XCTest
@testable import HEX

/// A field with no suggestions has no bar (`FullKeyboardView+NoBar`): which fields those
/// are, and where notices go, without the keyboard's height changing.
@MainActor
final class KeyboardNoBarTests: XCTestCase {
    /// The rows described are iOS 27's; CI runs an older simulator.
    private var runningSystemMajorVersion = 0

    override func setUp() {
        super.setUp()
        runningSystemMajorVersion = KeyboardLanguage.systemMajorVersion
        KeyboardLanguage.systemMajorVersion = 27
    }

    override func tearDown() {
        KeyboardLanguage.systemMajorVersion = runningSystemMajorVersion
        super.tearDown()
    }

    private func keyboard(
        _ configure: (NoBarTarget) -> Void = { _ in }, fullAccess: Bool = true, pad: KeyboardPadPlacement? = nil
    ) -> (FullKeyboardView, NoBarTarget, KeyboardViewModel) {
        let target = NoBarTarget()
        configure(target)
        let model = KeyboardViewModel()
        model.hasFullAccess = fullAccess
        let view = FullKeyboardView(model: model, target: target)
        view.engine.pad = pad
        view.engine.configureForField()
        view.refreshStrip()
        layout(view)
        return (view, target, model)
    }

    private func layout(_ view: FullKeyboardView) {
        let width: CGFloat = switch view.engine.pad {
        case nil: 402
        case .docked: 744
        case .floating: 320
        }
        view.frame = CGRect(x: 0, y: 0, width: width, height: view.preferredHeight)
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    private func terminal(_ target: NoBarTarget) { target.autocorrectionType = .no }

    /// The iPhone and the docked iPad, which are alike here.
    private let devices: [KeyboardPadPlacement?] = [nil, .docked(.mini)]

    func testOnlyFieldsWithSuggestionsHaveABar() {
        for pad in devices {
            func shows(_ configure: (NoBarTarget) -> Void = { _ in }) -> Bool {
                let view = keyboard(configure, pad: pad).0
                XCTAssertEqual(view.engine.layout.metrics.showsBar, view.engine.showsBar)
                return view.engine.showsBar
            }
            XCTAssertTrue(shows())
            XCTAssertFalse(shows(terminal), "Horde's terminal")
            XCTAssertFalse(shows { $0.keyboardType = .numberPad })
            XCTAssertFalse(shows { $0.keyboardType = .URL })
            XCTAssertTrue(shows { $0.keyboardType = .webSearch })
            XCTAssertTrue(shows { $0.textContentType = .username; $0.autocorrectionType = .no }, "the way to Apple's Passwords")
        }
    }

    /// A floating iPad keyboard has its Hex key in the bar, so it keeps the bar in every field.
    func testAFloatingPadKeepsItsBar() throws {
        let words = keyboard(pad: .floating).0, shell = keyboard(terminal, pad: .floating).0
        XCTAssertTrue(shell.engine.showsBar)
        XCTAssertEqual(shell.preferredHeight, words.preferredHeight)
        XCTAssertLessThan(try XCTUnwrap(shell.engine.layout.key(.hex)).row, 0)
    }

    /// Pi's prompt in Horde takes corrections with no bar, and stays as high as the shell beside it,
    /// also while Horde turns autocorrection off in it for a `/command` or an `@file`.
    func testPisPromptIsAsHighAsAShell() {
        devices.forEach(checkPisPromptIsAsHighAsAShell)
    }

    private func checkPisPromptIsAsHighAsAShell(on pad: KeyboardPadPlacement?) {
        let (view, target, _) = keyboard(terminal, pad: pad)
        let shell = view.preferredHeight
        let keys = view.engine.layout.keys
        view.onPreferredHeightChange = { XCTFail("the height is asked for again") }
        for (type, autocorrection) in [(prompt, .yes), (prompt, .default), (prompt, .no), (promptSelection, .yes), (shellSelection, .no), (nil, .no)] as [(UITextContentType?, UITextAutocorrectionType)] {
            target.textContentType = type
            target.autocorrectionType = autocorrection
            view.textDidChange()
            layout(view)
            XCTAssertFalse(view.engine.showsBar)
            XCTAssertEqual(view.preferredHeight, shell)
            XCTAssertEqual(view.engine.layout.keys, keys)
        }
        view.onPreferredHeightChange = nil
        target.autocorrectionType = .default
        view.textDidChange()
        XCTAssertTrue(view.engine.showsBar, "every other field with suggestions keeps it")
    }

    private let prompt = UITextContentType(rawValue: "com.eli0shin.horde.prompt")
    private let promptSelection = UITextContentType(rawValue: "com.eli0shin.horde.prompt.selection")
    private let shellSelection = UITextContentType(rawValue: "com.eli0shin.horde.selection")

    /// Types `text` on the keys of a field ("<" is delete), with words learned kept to the test;
    /// `then` sees the engine after it.
    @discardableResult
    private func typed(
        _ text: String, in target: NoBarTarget, execution: SuggestionWorker.Execution = .immediate,
        journal: TypingJournal? = nil, then: (FullKeyboardEngine) throws -> Void = { _ in }
    ) throws -> String {
        let suite = "KeyboardNoBarTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let engine = FullKeyboardEngine(
            suggestionExecution: execution, target: target,
            autocorrect: AutocorrectEngine(checker: SystemTextChecker(), learnedWords: LearnedWordsStore(defaults: defaults))
        )
        engine.journal = journal
        engine.autocorrect.contextModel = .bundled("en")
        if execution == .background { engine.letterOdds = .bundled("en") }
        var now = 100.0
        engine.clock = { now }
        engine.width = 402
        engine.configureForField()
        func tap(_ kind: KeyKind) throws {
            let frame = try XCTUnwrap(engine.layout.key(kind), "\(kind)").frame
            engine.touchBegan(id: 1, at: CGPoint(x: frame.midX, y: frame.midY))
            engine.touchEnded(id: 1, at: CGPoint(x: frame.midX, y: frame.midY))
            now += 0.45
        }
        for character in text {
            switch character {
            case "<": try tap(.delete)
            case " ": try tap(.space)
            default:
                if character.isUppercase { try tap(.shift) }
                let key = KeyKind.character(character.lowercased())
                for page in [KeyboardLayer.letters, .numbers, .symbols] where engine.layout.key(key) == nil {
                    if engine.layout.key(.layerSwitch(page)) != nil { try tap(.layerSwitch(page)) }
                }
                try tap(key)
            }
        }
        try then(engine)
        return target.text
    }

    private func promptField(_ text: String = "") -> NoBarTarget {
        let target = NoBarTarget()
        target.textContentType = prompt
        target.smartQuotesType = .no
        target.smartDashesType = .no
        target.text = text
        return target
    }

    /// With no bar to offer it, delete right after a correction puts back what was typed, and the
    /// next space keeps it; typed again, it is corrected again. Elsewhere delete takes the space alone and the bar offers the word.
    func testDeleteRightAfterACorrectionInPisPromptPutsBackWhatWasTyped() throws {
        for (keys, text) in [
            ("fix teh ", "fix the "), ("fix teh <", "fix teh"), ("fix teh < ", "fix teh "), ("fix teh <<", "fix te"),
            ("fix teh,", "fix the,"), ("fix teh,<", "fix teh"), ("fix teh < teh ", "fix teh the "),
            // Not right after it: delete takes a character, back at the correction too.
            ("fix teh a<", "fix the "), ("fix teh a<<", "fix the"), ("fix the <", "fix the"),
        ] {
            XCTAssertEqual(try typed(keys, in: promptField()), text, keys)
        }
        XCTAssertEqual(try typed("fix teh <", in: NoBarTarget()), "fix the")
        // Mid-sentence the space after the word is held, not typed.
        let target = promptField("fix ")
        target.after = " bug"
        XCTAssertEqual(try typed("teh <", in: target), "fix teh")
    }

    func testCodeInPisPromptStaysAsTyped() throws {
        for text in [
            "/modle ", "/skill:teh ", "@teh ", "@src/teh ", "$teh ", "--teh ", "=teh ", "foo(teh ", "foo_teh ", "fooTeh ", "isLinux ",
            "npm run ", "tmux ", "argv, ", "herdr ", "impl ", "usize ",
        ] {
            XCTAssertEqual(try typed(text, in: promptField()), text)
        }
        XCTAssertEqual(try typed("teh ", in: promptField("run `")), "run `teh ")
        XCTAssertEqual(try typed("(teh ", in: promptField()), "(the ")
        XCTAssertEqual(try typed("npm ", in: NoBarTarget()), "nom ", "as before in other apps")
        XCTAssertEqual(try typed("isLinux ", in: NoBarTarget()), "is Linux ")

        let target = promptField()
        target.autocorrectionType = .no
        XCTAssertEqual(try typed("fix teh ", in: target), "fix teh ")
    }

    /// Where Pi's prompt keeps the bar (a floating iPad keyboard, Tools in the bar), it highlights only what space
    /// will put in, and tapping code as typed there turns nothing down.
    func testTheBarOffersNoCorrectionOfCodeAsSpaces() throws {
        func highlighted(_ text: String, in target: NoBarTarget) throws -> String? {
            var word: String?
            try typed(text, in: target) { word = $0.suggestions.first(where: \.willAutoReplace)?.replacement }
            return word
        }
        XCTAssertEqual(try highlighted("teh", in: promptField()), "the")
        XCTAssertEqual(try highlighted("npm", in: NoBarTarget()), "nom")
        for text in ["npm", "isLinux", "$teh"] {
            XCTAssertNil(try highlighted(text, in: promptField()), text)
        }

        func kept(_ word: String, in target: NoBarTarget) throws -> (own: Bool, turnedDown: Bool) {
            let suite = "KeyboardNoBarTests-\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let journal = TypingJournal(directory: folder, settings: TypingJournalSettings(defaults: defaults))
            var own = false
            let text = try typed(word, in: target, journal: journal) {
                let literal = try XCTUnwrap($0.suggestions.first)
                XCTAssertEqual(literal.kind, .keepLiteral)
                $0.acceptSuggestion(literal)
                own = $0.autocorrect.learnedWords.contains(word)
            }
            XCTAssertEqual(text, word + " ")
            journal.flush()
            _ = journal.writeCount // waits for the write
            let stored = TypingJournal.load(from: folder.appendingPathComponent(TypingJournal.fileName))
            return (own, stored.corrections.contains { $0.kind == .keptTyped })
        }
        // While the search for the last letter runs, the bar carries the words before it.
        try typed("teh", in: promptField(), execution: .background) { engine in
            let end = Date().addingTimeInterval(5)
            while !engine.suggestions.contains(where: \.willAutoReplace), Date() < end {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            XCTAssertTrue(engine.suggestions.contains(where: \.willAutoReplace))
            for kind in [KeyKind.shift, .character("x")] {
                let key = try XCTUnwrap(engine.layout.key(kind)).frame
                engine.touchBegan(id: 1, at: CGPoint(x: key.midX, y: key.midY))
                engine.touchEnded(id: 1, at: CGPoint(x: key.midX, y: key.midY))
            }
            XCTAssertEqual(engine.target.documentContextBeforeInput, "tehX")
            XCTAssertGreaterThan(engine.suggestions.count, 1)
            XCTAssertFalse(engine.suggestions.contains(where: \.willAutoReplace))
        }
        XCTAssertTrue(try kept("npm", in: NoBarTarget()) == (true, true))
        XCTAssertTrue(try kept("npm", in: promptField()) == (false, false))
    }

    func testTheBarComesAndGoesWithTheField() {
        let (view, target, _) = keyboard()
        let tall = view.preferredHeight
        var asked = 0
        view.onPreferredHeightChange = { asked += 1 }
        target.autocorrectionType = .no
        view.textDidChange()
        XCTAssertFalse(view.engine.showsBar)
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(tall - view.preferredHeight, 27, accuracy: 0.001, "52 pt above row 1 to Apple's 25")
        target.autocorrectionType = .default
        view.textDidChange()
        XCTAssertEqual(view.preferredHeight, tall)
    }

    /// A bar gives row 1 the taps in its bottom rim while you type. Without one the view ends above
    /// row 1 and iOS never delivers a tap over it, so the keyboard keeps that much room itself.
    func testWithoutABarTheTopRowTakesTapsAsHighAsUnderOne() throws {
        func reach(_ shape: Shape, showsBar: Bool) throws -> CGFloat {
            let (engine, _) = keys(shape, showsBar: showsBar)
            let a = try XCTUnwrap(engine.layout.key(.character("a"))).frame
            engine.touchBegan(id: 1, at: CGPoint(x: a.midX, y: a.midY))
            let t = try XCTUnwrap(engine.layout.key(.character("t"))).frame
            var up: CGFloat = 0
            while t.minY - up - 0.5 >= 0 {
                let point = CGPoint(x: t.midX, y: t.minY - up - 0.5)
                guard point.y >= engine.layout.touchAreaFrame.minY || engine.takesStripTouch(at: point),
                      engine.key(at: point)?.kind == .character("t") else { break }
                up += 0.5
            }
            return up
        }
        for shape in Shape.all {
            let bar = try reach(shape, showsBar: true)
            XCTAssertGreaterThanOrEqual(bar, 8, "\(shape)")
            XCTAssertGreaterThanOrEqual(try reach(shape, showsBar: false), bar, "\(shape)")
        }
    }

    /// Eli's typing in Horde's terminal on the closed Duo: top-row taps 36 pt above the middle of
    /// their keys, which typed under the bar, typed nothing without it ("a d s hs b").
    func testHighTopRowTapsTypeOnTheClosedDuo() throws {
        let shape = try XCTUnwrap(Shape.all.first { $0.posture == .cover && $0.orientation == .portrait })
        for showsBar in [true, false] {
            let (engine, target) = keys(shape, showsBar: showsBar)
            let phrase = "a word so i put his bow"
            for (id, letter) in phrase.enumerated() {
                let key = try XCTUnwrap(engine.layout.key(letter == " " ? .space : .character(String(letter))))
                let point = CGPoint(x: key.frame.midX, y: key.frame.midY - (key.row == 0 ? 36 : 0))
                // What iOS and the view let through to the keys.
                guard point.y >= 0, point.y >= engine.layout.touchAreaFrame.minY || engine.takesStripTouch(at: point) else { continue }
                engine.touchBegan(id: id, at: point)
                engine.touchEnded(id: id, at: point)
            }
            XCTAssertEqual(target.text, phrase, "bar: \(showsBar)")
        }
    }

    /// iOS's own tap recognizer on the keyboard's window never gets a touch the keys take, and is back
    /// for the next one; its swipes, and touches on the bar, keep theirs.
    func testIOSsTapsDoNotTakeTheKeysTouches() throws {
        for (configure, top) in [(terminal, true), ({ _ in }, false)] as [((NoBarTarget) -> Void, Bool)] {
            let (view, _, _) = keyboard(configure)
            let window = UIWindow(frame: view.bounds)
            window.addSubview(view)
            window.isHidden = false
            layout(view)
            let tap = UITapGestureRecognizer(), off = UITapGestureRecognizer(), pan = UIPanGestureRecognizer()
            off.isEnabled = false
            [tap, off, pan].forEach(window.addGestureRecognizer)

            let w = try XCTUnwrap(view.engine.layout.key(.character("w"))).frame
            for y in [w.midY, top ? 1 : w.minY] {
                XCTAssertTrue(window.hitTest(CGPoint(x: w.midX, y: y), with: nil) === view.plane)
                XCTAssertFalse(tap.isEnabled, "the key's touch is not the tap's")
                XCTAssertTrue(pan.isEnabled)
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                XCTAssertTrue(tap.isEnabled)
                XCTAssertFalse(off.isEnabled, "one that was off stays off")
            }
            if !top {
                XCTAssertFalse(window.hitTest(CGPoint(x: w.midX, y: 4), with: nil) === view.plane)
                XCTAssertTrue(tap.isEnabled, "the bar's")
            }
            window.isHidden = true
        }
    }

    private struct Shape {
        let width: CGFloat, orientation: KeyboardOrientation, posture: KeyboardPosture, inset: CGFloat
        var pad: KeyboardPadPlacement?
        static let all = [
            Shape(width: 402, orientation: .portrait, posture: .phone, inset: 0),
            Shape(width: 874, orientation: .landscape, posture: .phone, inset: 0),
            Shape(width: 452, orientation: .portrait, posture: .cover, inset: 7),
            Shape(width: 528, orientation: .landscape, posture: .cover, inset: 75),
            Shape(width: 655, orientation: .portrait, posture: .unfoldedTall, inset: 7),
            Shape(width: 801, orientation: .portrait, posture: .unfoldedWide, inset: 75),
            Shape(width: 744, orientation: .portrait, posture: .phone, inset: 0, pad: .docked(.mini)),
            Shape(width: 1133, orientation: .landscape, posture: .phone, inset: 0, pad: .docked(.mini)),
            Shape(width: 834, orientation: .portrait, posture: .phone, inset: 0, pad: .docked(.medium)),
            Shape(width: 1210, orientation: .landscape, posture: .phone, inset: 0, pad: .docked(.medium)),
            Shape(width: 1032, orientation: .portrait, posture: .phone, inset: 0, pad: .docked(.large)),
            Shape(width: 1376, orientation: .landscape, posture: .phone, inset: 0, pad: .docked(.large)),
        ]
    }

    private func keys(_ shape: Shape, showsBar: Bool) -> (FullKeyboardEngine, NoBarTarget) {
        let target = NoBarTarget()
        terminal(target)
        let engine = FullKeyboardEngine(suggestionExecution: .immediate, target: target)
        // The bar takes a high tap only soon after the last key: a slow machine changes nothing.
        engine.clock = { 100 }
        engine.width = shape.width
        engine.orientation = shape.orientation
        engine.posture = shape.posture
        engine.windowInset = shape.inset
        engine.pad = shape.pad
        engine.joinsUnfoldedKeyboard = true
        engine.configureForField()
        engine.showsBar = showsBar
        return (engine, target)
    }

    /// Undo dictation and Paste are the bar's: a field with none offers neither.
    func testUndoDictationStaysWithTheBar() {
        let cases: [((NoBarTarget) -> Void, Bool)] = [({ _ in }, true), (terminal, false)]
        for (pad, (configure, offered)) in devices.flatMap({ pad in cases.map { (pad, $0) } }) {
            let (view, target, _) = keyboard(configure, pad: pad)
            let keys = view.engine.layout.keys, height = view.preferredHeight
            target.insertText("ls -la")
            view.didInsertDictation("ls -la")
            layout(view)
            let undo = view.stripView.words.subviews.contains { ($0 as? UIButton)?.configuration?.title == "Undo dictation" && !$0.isHidden }
            XCTAssertEqual(undo, offered)
            XCTAssertEqual(view.engine.layout.keys, keys)
            XCTAssertEqual(view.preferredHeight, height)
        }
    }

    func testANoticeIsACardOverRowOneUntilAKeyIsTyped() throws {
        try devices.forEach(checkANoticeIsACardOverRowOneUntilAKeyIsTyped)
    }

    private func checkANoticeIsACardOverRowOneUntilAKeyIsTyped(on pad: KeyboardPadPlacement?) throws {
        let (view, target, _) = keyboard(terminal, fullAccess: false, pad: pad)
        let height = view.preferredHeight
        view.showFullAccessHint()
        layout(view)
        XCTAssertEqual(view.preferredHeight, height)
        XCTAssertEqual(view.plane.coveredRows, [0])
        let q = try XCTUnwrap(view.engine.layout.key(.character("q"))).frame
        XCTAssertTrue(view.stripView.frame.contains(q))
        XCTAssertFalse(view.hitTest(CGPoint(x: q.midX, y: q.midY), with: nil) === view.plane, "the card's, not q's")
        XCTAssertTrue(view.stripView.words.subviews.contains { $0 is FullAccessHintView && !$0.isHidden })
        let a = try XCTUnwrap(view.engine.layout.key(.character("a"))).frame
        view.engine.touchBegan(id: 1, at: CGPoint(x: a.midX, y: a.midY))
        view.engine.touchEnded(id: 1, at: CGPoint(x: a.midX, y: a.midY))
        XCTAssertEqual(target.text.lowercased(), "a")
        XCTAssertEqual(view.plane.coveredRows, [])
    }

    /// The Hex key tapped again after typing put its card away says again why it can't dictate.
    func testTheHexKeySaysWhyAgainAfterTyping() throws {
        let (view, _, model) = keyboard(terminal)
        func tap() {
            view.hexKeyHeld()
            model.showDictationBlock(.memory)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            view.refreshStrip()
        }
        tap()
        XCTAssertEqual(view.plane.coveredRows, [0])
        let a = try XCTUnwrap(view.engine.layout.key(.character("a"))).frame
        view.engine.touchBegan(id: 1, at: CGPoint(x: a.midX, y: a.midY))
        view.engine.touchEnded(id: 1, at: CGPoint(x: a.midX, y: a.midY))
        XCTAssertEqual(view.plane.coveredRows, [])
        XCTAssertNotNil(model.dictationBlock, "still set, only put away")
        tap()
        XCTAssertEqual(view.plane.coveredRows, [0])
    }

    /// A docked iPad's menu opens above its bottom-row Hex key under a bar, as it did. With no bar
    /// a long one has too little room there and stands beside the key, inside the keyboard.
    func testADockedPadsMenuStaysAboveTheKey() throws {
        let menu = HexStyleMenuView(frame: CGRect(x: 0, y: 0, width: 744, height: 310))
        menu.moreLanguages = ["da-DK", "de-DE", "es-ES", "fr-FR", "it-IT", "nb-NO", "nl-NL", "pt-BR"]
        menu.anchor = CGRect(x: 130, y: 245.5, width: 56, height: 55.5)
        menu.show(page: .moreLanguages)
        menu.layoutIfNeeded()
        XCTAssertLessThanOrEqual(try XCTUnwrap(menu.subviews.first).frame.maxY, 245.5)

        for (configure, beside) in [({ _ in }, false), (terminal, true)] as [((NoBarTarget) -> Void, Bool)] {
            let (view, _, _) = keyboard(configure, pad: .docked(.mini))
            view.debugShowStyleMenu(page: .moreLanguages)
            let menu = try XCTUnwrap(view.subviews.compactMap { $0 as? HexStyleMenuView }.first)
            menu.moreLanguages = ["da-DK", "de-DE", "es-ES", "fr-FR", "it-IT", "nb-NO", "nl-NL", "pt-BR"]
            menu.show(page: .moreLanguages)
            menu.layoutIfNeeded()
            let panel = try XCTUnwrap(menu.subviews.first).frame
            let hex = try XCTUnwrap(view.engine.layout.key(.hex)).frame
            XCTAssertTrue(view.bounds.contains(panel), "\(panel)")
            XCTAssertTrue(beside ? panel.minX > hex.maxX : panel.maxY < hex.minY, "\(panel) \(hex)")
        }
    }

    /// Where the Hex key's menu doesn't fit above it, as with no bar, it stands beside the key; its
    /// rows are tall enough to slide onto either way, and it stays inside the keyboard.
    func testTheStyleMenuStandsBesideTheKey() throws {
        func controls(_ view: UIView) -> [UIControl] {
            view.subviews.flatMap { ($0 as? UIControl).map { [$0] } ?? controls($0) }
        }
        for (configure, beside) in [({ _ in }, false), (terminal, true)] as [((NoBarTarget) -> Void, Bool)] {
            let (view, _, _) = keyboard(configure)
            view.debugShowStyleMenu()
            let menu = try XCTUnwrap(view.subviews.first { $0 is HexStyleMenuView })
            menu.layoutIfNeeded()
            let panel = try XCTUnwrap(menu.subviews.first).frame
            let hex = view.engine.layout.key(.hex)!.frame
            XCTAssertTrue(view.bounds.contains(panel))
            XCTAssertTrue(beside ? panel.maxX < hex.minX : panel.maxY < hex.minY, "\(panel) \(hex)")
            let rows = controls(menu)
            XCTAssertGreaterThanOrEqual(rows.count, 4)
            XCTAssertTrue(rows.allSatisfy { $0.frame.height >= 26 }, "\(rows.map(\.frame.height))")
        }
    }

    func testDictatingTakesTheBottomRowAndKeepsTheHeight() throws {
        let fields: [(NoBarTarget) -> Void] = [{ _ in }, terminal]
        for (pad, configure) in devices.flatMap({ pad in fields.map { (pad, $0) } }) {
            let (view, _, model) = keyboard(configure, pad: pad)
            let height = view.preferredHeight
            let hex = view.hexKey.center
            let t0 = 10_000.0
            model.liveText.begin(showsPreview: true, typesIntoField: false)
            model.configureFixture(
                snapshot: KeyboardSnapshot(state: .recording, heartbeat: t0, expiresAt: t0 + 900, recordingStartedAt: t0 - 1, audioLevel: 0.4, jobID: "live"),
                now: t0
            )
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            layout(view)
            XCTAssertEqual(view.preferredHeight, height)
            XCTAssertEqual(view.plane.coveredRows.contains(3), true)
            let row = try XCTUnwrap(view.engine.layout.recordingRow)
            if pad == nil {
                XCTAssertEqual(view.hitTest(hex, with: nil)?.accessibilityLabel, "Done", "the same spot starts and finishes")
            }
            XCTAssertEqual(view.hitTest(CGPoint(x: row.done.midX, y: row.done.midY), with: nil)?.accessibilityLabel, "Done")
            XCTAssertEqual(view.hitTest(CGPoint(x: row.cancel.midX, y: row.cancel.midY), with: nil)?.accessibilityLabel, "Cancel dictation")
            let words = try XCTUnwrap(view.subviews.first { $0 is LiveDictationPreviewView })
            XCTAssertEqual(words.frame.minY, 0)
            XCTAssertEqual(words.frame.maxY, row.band.minY, accuracy: 0.001)
        }
    }

    /// Docked or floated with a notice up in a field with no suggestions, the notice moves between the
    /// card over row 1 and the floating keyboard's bar, and what else that bar had goes.
    func testDockingAndFloatingMoveANotice() throws {
        let (view, _, _) = keyboard(terminal, fullAccess: false, pad: .floating)
        view.didInsertDictation("ls -la")
        view.showFullAccessHint()
        layout(view)
        XCTAssertEqual(view.plane.coveredRows, [])
        func hint() -> Bool { view.stripView.words.subviews.contains { $0 is FullAccessHintView && !$0.isHidden } }
        func undo() -> Bool {
            view.stripView.words.subviews.contains { ($0 as? UIButton)?.configuration?.title == "Undo dictation" && !$0.isHidden }
        }
        // As `syncPosture` does, which needs a window.
        func move(to pad: KeyboardPadPlacement) {
            view.engine.pad = pad
            view.syncBar()
            layout(view)
            layout(view)
        }
        for _ in 0..<2 {
            move(to: .docked(.mini))
            var q = try XCTUnwrap(view.engine.layout.key(.character("q"))).frame
            XCTAssertFalse(view.engine.showsBar)
            XCTAssertTrue(hint())
            XCTAssertTrue(view.stripView.showsCard)
            XCTAssertEqual(view.plane.coveredRows, [0])
            XCTAssertTrue(view.stripView.frame.contains(q))

            move(to: .floating)
            q = try XCTUnwrap(view.engine.layout.key(.character("q"))).frame
            XCTAssertTrue(view.engine.showsBar)
            XCTAssertTrue(hint())
            XCTAssertFalse(view.stripView.showsCard)
            XCTAssertEqual(view.plane.coveredRows, [], "q to p are back")
            XCTAssertTrue(view.hitTest(CGPoint(x: q.midX, y: q.midY), with: nil) === view.plane)
        }
        view.hideFullAccessHint()
        view.didInsertDictation("ls -la")
        XCTAssertTrue(undo())
        move(to: .docked(.mini))
        XCTAssertFalse(undo(), "nothing of the bar's is left over the keys")
    }

    /// Floated while dictating below the bar, the dictation takes the bar: no suggestions behind its
    /// dots. Docked again, the suggestions carry on, and they are there once it ends.
    func testFloatingWhileDictatingPutsTheSuggestionsAway() {
        let (view, _, model) = keyboard(pad: .docked(.mini))
        func dictate(_ state: KeyboardDictationState) {
            let t0 = 10_000.0
            model.liveText.begin(showsPreview: false, typesIntoField: false)
            model.configureFixture(
                snapshot: KeyboardSnapshot(state: state, heartbeat: t0, expiresAt: t0 + 900, recordingStartedAt: t0 - 1, audioLevel: 0.4, jobID: "live"),
                now: t0
            )
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            layout(view)
        }
        for endsDocked in [false, true] {
            dictate(.recording)
            XCTAssertFalse(view.stripView.isHidden)
            XCTAssertEqual(view.plane.coveredRows, [3])
            view.engine.pad = .floating
            layout(view)
            XCTAssertTrue(view.stripView.isHidden, "the dots have the bar")
            XCTAssertEqual(view.plane.coveredRows, [], "the bottom row is back")
            if endsDocked {
                view.engine.pad = .docked(.mini)
                layout(view)
                XCTAssertFalse(view.stripView.isHidden)
                XCTAssertEqual(view.stripView.alpha, 1)
                XCTAssertTrue(view.stripView.isDictating)
                XCTAssertEqual(view.plane.coveredRows, [3])
            }
            dictate(.ready)
            XCTAssertFalse(view.stripView.isHidden)
            XCTAssertEqual(view.stripView.alpha, 1)
            XCTAssertFalse(view.stripView.isDictating)
            XCTAssertFalse(view.hexKey.isHidden)
            XCTAssertEqual(view.plane.coveredRows, [])
            view.engine.pad = .docked(.mini)
            layout(view)
        }
    }

    /// A dictation that starts in a floating iPad keyboard's bar and ends docked, below the bar, gives
    /// the bar back.
    func testDockingWhileDictatingBringsTheBarBack() {
        let (view, _, model) = keyboard(pad: .floating)
        func dictate(_ state: KeyboardDictationState) {
            let t0 = 10_000.0
            model.liveText.begin(showsPreview: false, typesIntoField: false)
            model.configureFixture(
                snapshot: KeyboardSnapshot(state: state, heartbeat: t0, expiresAt: t0 + 900, recordingStartedAt: t0 - 1, audioLevel: 0.4, jobID: "live"),
                now: t0
            )
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            layout(view)
        }
        dictate(.recording)
        XCTAssertTrue(view.stripView.isHidden, "the dictation has the bar")
        view.engine.pad = .docked(.mini)
        layout(view)
        dictate(.ready)
        XCTAssertFalse(view.stripView.isHidden)
        XCTAssertEqual(view.stripView.alpha, 1)
        XCTAssertFalse(view.hexKey.isHidden)
        XCTAssertEqual(view.hexKey.transform, .identity)
        XCTAssertEqual(view.plane.coveredRows, [])
    }

    /// With Live words out of the bar it stays while you dictate, for its suggestions alone:
    /// Paste or Undo would change the text the dictation goes into.
    func testDictatingClosesTheBarsToolsAndPaste() throws {
        let settings = FullKeyboardSettings()
        let wasOn = settings.barTools
        settings.barTools = true
        defer { settings.barTools = wasOn }
        let (view, _, model) = keyboard()
        let tools = try XCTUnwrap(view.stripView.tools)
        func dictate(_ state: KeyboardDictationState) {
            let t0 = 10_000.0
            model.liveText.begin(showsPreview: false, typesIntoField: false)
            model.configureFixture(
                snapshot: KeyboardSnapshot(state: state, heartbeat: t0, expiresAt: t0 + 900, recordingStartedAt: t0 - 1, audioLevel: 0.4, jobID: "live"),
                now: t0
            )
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            layout(view)
        }
        func paste() -> Bool {
            view.stripView.words.subviews.contains { ($0 as? UIButton)?.configuration?.title == "Paste dictation" && !$0.isHidden }
        }
        func stoppedNotice() -> Bool {
            view.stripView.words.subviews.contains { $0 is FullAccessHintView && !$0.isHidden }
        }
        model.offeredDictation = "hello"
        view.refreshStrip()
        XCTAssertTrue(paste())
        view.debugToggleTools()
        XCTAssertTrue(tools.isOpen)

        dictate(.recording)
        XCTAssertFalse(view.stripView.isHidden, "the suggestions carry on")
        XCTAssertFalse(tools.isOpen)
        XCTAssertTrue(tools.isHidden, "nor can the arrow open them again")
        model.offeredDictation = "hello"
        view.refreshStrip()
        XCTAssertFalse(paste())
        model.showStoppedNote(45)
        view.refreshStrip()
        XCTAssertFalse(stoppedNotice(), "it has a Paste of its own")

        dictate(.ready)
        model.offeredDictation = "hello"
        view.refreshStrip()
        XCTAssertTrue(stoppedNotice())
        model.showStoppedNote(nil)
        view.refreshStrip()
        XCTAssertFalse(tools.isOpen)
        XCTAssertFalse(tools.isHidden)
        model.offeredDictation = "hello"
        view.refreshStrip()
        XCTAssertTrue(paste())
    }
}

@MainActor
private final class NoBarTarget: KeyboardTextTarget {
    var text = ""
    var autocorrectionType: UITextAutocorrectionType? = .default
    var keyboardType: UIKeyboardType? = .default
    var textContentType: UITextContentType?
    var documentContextBeforeInput: String? { text.isEmpty ? nil : text }
    var after: String?
    var documentContextAfterInput: String? { after }
    var hasText: Bool { !text.isEmpty }
    var autocapitalizationType: UITextAutocapitalizationType? { UITextAutocapitalizationType.none }
    var returnKeyType: UIReturnKeyType? { .default }
    var keyboardAppearance: UIKeyboardAppearance? { .default }
    var smartQuotesType: UITextSmartQuotesType? = .default
    var smartDashesType: UITextSmartDashesType? = .default
    func insertText(_ text: String) { self.text += text }
    func deleteBackward() { if !text.isEmpty { text.removeLast() } }
}

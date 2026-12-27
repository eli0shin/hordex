import UIKit
import XCTest
@testable import HEX

/// Undoing a correction: the word stays as typed where it was put back, is corrected again the
/// next time it is typed, and is learned at the third undo of the same correction.
@MainActor
final class UndoneCorrectionsTests: XCTestCase {
    private var directory: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var settings: TypingJournalSettings!
    private var target: FixtureTextTarget!
    private var journal: TypingJournal?
    private var now: TimeInterval = 200

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("undone-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        suiteName = "UndoneCorrectionsTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        settings = TypingJournalSettings(defaults: defaults)
        settings.isEnabled = true
    }

    override func tearDown() async throws {
        journal = nil
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suiteName)
    }

    /// The words Typing insights lists.
    private var listed: [String] {
        journal?.flush()
        return settings.learnedWords(with: TypingJournal.load(from: directory.appendingPathComponent(TypingJournal.fileName)))
    }

    /// A keyboard started now, with nothing in memory of the ones before: an empty field, or Pi's
    /// prompt. The bundled typing model corrects a word by the one after it, too.
    private func keyboard(inPi: Bool = false) throws -> FullKeyboardEngine {
        journal?.flush()
        journal = settings.isEnabled ? TypingJournal(directory: directory, settings: settings, saveInterval: 60) : nil
        target = FixtureTextTarget()
        target.autocapitalizationType = UITextAutocapitalizationType.none
        if inPi { target.textContentType = UITextContentType(rawValue: "com.eli0shin.horde.prompt") }
        let autocorrect = AutocorrectEngine(checker: SystemTextChecker(), learnedWords: LearnedWordsStore(defaults: defaults))
        let model = try XCTUnwrap(TypingDecoderModel.bundled("en"))
        autocorrect.contextModel = model
        autocorrect.decoder = TypingDecoder(model: model)
        let engine = FullKeyboardEngine(suggestionExecution: .immediate, target: target, autocorrect: autocorrect)
        engine.width = 393
        engine.letterOdds = model
        engine.clock = { [unowned self] in now }
        engine.journal = journal
        engine.configureForField()
        return engine
    }

    private func type(_ text: String, on engine: FullKeyboardEngine) {
        for character in text { tap(character == " " ? .space : .character(String(character)), on: engine) }
    }

    private func tap(_ kind: KeyKind, on engine: FullKeyboardEngine) {
        let frame = engine.layout.key(kind)!.frame
        engine.touchBegan(id: 1, at: CGPoint(x: frame.midX, y: frame.midY))
        engine.touchEnded(id: 1, at: CGPoint(x: frame.midX, y: frame.midY))
        now += 0.45
    }

    /// Delete, and where that takes only the space, the strip's revert.
    private func undo(on engine: FullKeyboardEngine) throws {
        tap(.delete, on: engine)
        if !engine.target.isPiPrompt {
            engine.acceptSuggestion(try XCTUnwrap(engine.suggestions.first { $0.kind == .revert }))
        }
    }

    private func undoTeh(on engine: FullKeyboardEngine) throws {
        let before = target.text
        type("teh ", on: engine)
        XCTAssertEqual(target.text, before + "the ")
        try undo(on: engine)
        XCTAssertEqual(target.text, before + "teh")
    }

    private func clear(on engine: FullKeyboardEngine) {
        while target.hasText { target.deleteBackward() }
        engine.textDidChange()
        now += 1
    }

    func testTheThirdUndoLearnsTheWordAcrossKeyboards() throws {
        for (inPi, learns) in [(true, true), (true, false), (false, true), (false, false)] {
            let place = "\(inPi ? "Pi's prompt" : "an ordinary field"), Learn how I type \(learns ? "on" : "off")"
            settings.isEnabled = learns
            for undone in 1 ... 3 {
                let engine = try keyboard(inPi: inPi)
                try undoTeh(on: engine)
                type(" cat ", on: engine)
                XCTAssertEqual(target.text, "teh cat ", "left alone there, \(place)")
                XCTAssertEqual(listed, undone == 3 ? ["teh"] : [], "\(undone) undone, \(place)")
                type("teh ", on: engine)
                XCTAssertEqual(target.text, undone == 3 ? "teh cat teh " : "teh cat the ", "\(undone) undone, \(place)")
            }
            type("teh ", on: try keyboard(inPi: inPi))
            XCTAssertEqual(target.text, "teh ", place)

            // The x takes the count with the word: three more to learn it again.
            TypingJournal.removeLearnedWord("teh", in: directory, settings: settings)
            for _ in 1 ... 2 { try undoTeh(on: try keyboard(inPi: inPi)) }
            XCTAssertEqual(listed, [], place)
            TypingJournal.removeLearnedWord("teh", in: directory, settings: settings)
            for _ in 1 ... 2 { try undoTeh(on: try keyboard(inPi: inPi)) }
            XCTAssertEqual(listed, [], "the count of a word not learned yet goes too, \(place)")
            TypingJournal.removeLearnedWord("teh", in: directory, settings: settings)
        }
    }

    func testThreeUndosInOneFieldLearnTheWord() throws {
        let engine = try keyboard(inPi: true)
        for _ in 1 ... 3 {
            try undoTeh(on: engine)
            type(" ", on: engine)
        }
        XCTAssertEqual(listed, ["teh"])
        type("teh ", on: engine)
        XCTAssertEqual(target.text, "teh teh teh teh ")
    }

    /// "form the" is corrected once "the" is typed, and one delete undoes it everywhere.
    func testACorrectionOfTheWordBeforeCountsTheSame() throws {
        for undone in 1 ... 3 {
            let engine = try keyboard()
            type("away form the ", on: engine)
            XCTAssertEqual(target.text, "away from the ")
            tap(.delete, on: engine)
            XCTAssertEqual(target.text, "away form the ")
            // The strip puts the correction back, and undoing that is still the same undo.
            engine.acceptSuggestion(try XCTUnwrap(engine.suggestions.first { $0.kind == .secondary && $0.replacement == "from the" }))
            XCTAssertEqual(target.text, "away from the ")
            tap(.delete, on: engine)
            XCTAssertEqual(target.text, "away form the ")
            XCTAssertEqual(listed, undone == 3 ? ["form"] : [])
        }
        let engine = try keyboard()
        type("away form the ", on: engine)
        XCTAssertEqual(target.text, "away form the ")
    }

    /// In Pi's prompt the first of the deletes undoes the correction, and typing the word again is
    /// no second undo.
    func testErasingACorrectionAndTypingTheWordAgainCountsOnce() throws {
        for inPi in [true, false] {
            for undone in 1 ... 3 {
                let engine = try keyboard(inPi: inPi)
                type("fix teh ", on: engine)
                XCTAssertEqual(target.text, "fix the ")
                for _ in 1 ... 2 {
                    while target.text != "fix " { tap(.delete, on: engine) }
                    type("teh ", on: engine)
                    XCTAssertEqual(target.text, "fix teh ")
                }
                XCTAssertEqual(listed, undone == 3 ? ["teh"] : [])
            }
            TypingJournal.removeLearnedWord("teh", in: directory, settings: settings)
        }
    }

    /// Slid left on delete: the word erased and typed again, slid back, and slid past and back.
    func testAnUndoneWordStaysThroughASlideOnDelete() throws {
        for (steps, retyped) in [([1], "teh "), ([1, 0], " "), ([2, 1], "teh "), ([2, 0], " ")] {
            let engine = try keyboard(inPi: true)
            type("fix ", on: engine)
            try undoTeh(on: engine)
            let slide = DeleteWordSwipe(engine: engine, touchID: 1, startX: 0)
            for words in steps { slide.move(to: -engine.layout.letterWidth * (CGFloat(words) + 0.5)) }
            slide.finish()
            now += 1
            XCTAssertEqual(target.text, retyped == " " ? "fix teh" : "fix ", "\(steps)")
            type(retyped, on: engine)
            XCTAssertEqual(target.text, "fix teh ", "\(steps)")
            TypingJournal.removeLearnedWord("teh", in: directory, settings: settings)
        }
    }

    func testAnUndoneWordStaysWhenAnotherIsUndoneBeforeIt() throws {
        let engine = try keyboard(inPi: true)
        type("fix ", on: engine)
        try undoTeh(on: engine)
        target.adjustTextPosition(byCharacterOffset: -7)
        engine.textDidChange()
        now += 1
        type("adn ", on: engine)
        XCTAssertEqual(target.text, "and fix teh")
        try undo(on: engine)
        type(" ", on: engine)
        XCTAssertEqual(target.text, "adn fix teh")
        target.adjustTextPosition(byCharacterOffset: 7)
        engine.textDidChange()
        now += 1
        type(" ", on: engine)
        XCTAssertEqual(target.text, "adn fix teh ")
    }

    func testAnUndoneWordErasedForAnotherIsCorrectedWhenTypedNext() throws {
        let engine = try keyboard(inPi: true)
        type("fix ", on: engine)
        try undoTeh(on: engine)
        while target.text != "fix " { tap(.delete, on: engine) }
        type("cat teh ", on: engine)
        XCTAssertEqual(target.text, "fix cat the ")
    }

    func testAnUndoneWordStaysWhenTheTextBeforeItChanges() throws {
        for inPi in [true, false] {
            for start in ["fix ", String(repeating: "notes and open ", count: 6)] {
                let engine = try keyboard(inPi: inPi)
                target.insertText(start)
                engine.textDidChange()
                now += 1
                try undoTeh(on: engine)
                func move(_ offset: Int) {
                    target.adjustTextPosition(byCharacterOffset: offset)
                    engine.textDidChange()
                    now += 1
                }
                // A word typed near it, then one letter of it deleted.
                move(-4)
                type(" cat", on: engine)
                tap(.delete, on: engine)
                move(4)
                let edited = String(start.dropLast()) + " ca teh"
                XCTAssertEqual(target.text, edited)
                type(" ", on: engine)
                XCTAssertEqual(target.text, edited + " ")
                TypingJournal.removeLearnedWord("teh", in: directory, settings: settings)
            }
        }
    }

    func testAnUndoneWordStaysWhileItStands() throws {
        for inPi in [true, false] {
            let engine = try keyboard(inPi: inPi)
            type("fix ", on: engine)
            try undoTeh(on: engine)
            type(" ", on: engine)
            tap(.delete, on: engine)
            type(" ", on: engine)
            XCTAssertEqual(target.text, "fix teh ", "its space deleted and typed again")

            // The cursor leaves it and comes back.
            target.adjustTextPosition(byCharacterOffset: -8)
            engine.textDidChange()
            target.adjustTextPosition(byCharacterOffset: 7)
            engine.textDidChange()
            now += 1
            type(" ", on: engine)
            XCTAssertEqual(target.text, "fix teh ", "the space already there takes the one typed")
        }
    }

    func testTheSameTextTypedAfterASendIsCorrected() throws {
        for hostReports in [true, false] {
            let engine = try keyboard(inPi: true)
            try undoTeh(on: engine)
            type(" ", on: engine)
            while target.hasText { target.deleteBackward() }
            if hostReports { engine.textDidChange() }
            now += 1
            type("teh ", on: engine)
            XCTAssertEqual(target.text, "the ")
        }
    }

    /// What the journal and the list hold from before undos were counted.
    func testUndosRecordedBeforeBlockNothingAndLearnedWordsStay() throws {
        LearnedWordsStore(defaults: defaults).learn("adn")
        let old = TypingJournal(directory: directory, settings: settings, saveInterval: 60)
        for _ in 1 ... 3 { old.record(.undone, typed: "the", final: "teh", language: "en") }
        old.record(.undone, typed: "from", final: "form", language: "en")
        old.flush()

        let engine = try keyboard()
        XCTAssertEqual(listed, ["adn"])
        type("teh cat ", on: engine)
        XCTAssertEqual(target.text, "the cat ")
        clear(on: engine)
        type("away form the adn ", on: engine)
        XCTAssertEqual(target.text, "away from the adn ")
    }

    func testTappingTheWordAsTypedStillLearnsItAtOnce() throws {
        let engine = try keyboard()
        type("teh", on: engine)
        engine.acceptSuggestion(try XCTUnwrap(engine.suggestions.first { $0.kind == .keepLiteral }))
        XCTAssertEqual(listed, ["teh"])
    }

    func testUndosAreCountedByCorrectionAndLanguage() {
        let shared = LearnedWordsStore(defaults: defaults)
        for corrected in ["the", "tech", "The", "tech"] { XCTAssertFalse(shared.recordUndo("Teh", of: corrected)) }
        let french = shared.scoped(to: "fr")
        for _ in 1 ... 2 { XCTAssertFalse(french.recordUndo("teh", of: "the")) }
        XCTAssertEqual(LearnedWordsStore.allWords(in: defaults, everyLanguage: true), [])

        LearnedWordsStore.remove("teh", from: defaults)
        for _ in 1 ... 2 {
            XCTAssertFalse(shared.recordUndo("teh", of: "the"))
            XCTAssertFalse(french.recordUndo("teh", of: "the"))
        }
        XCTAssertTrue(french.recordUndo("teh", of: "the"))
        XCTAssertFalse(shared.contains("teh"))

        settings.eraseLearnedWords()
        XCTAssertFalse(LearnedWordsStore(defaults: defaults).recordUndo("teh", of: "the"), "Delete what Hex learned takes the counts")
    }

    /// Between "its" and "it's" an undo only leans the choice, however often.
    func testUndosBetweenAnApostrophePairNeverLearnTheWord() throws {
        for _ in 1 ... 3 {
            try keyboard().autocorrect.tookBack([.init(from: "well", to: "we'll")], leaving: "well see", after: "")
        }
        XCTAssertEqual(listed, [])
    }
}

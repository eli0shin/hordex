import UIKit
import XCTest
@testable import HEX

/// Typing insights › Learned words: the list, and what the x beside a word undoes, in a
/// keyboard that already runs too.
@MainActor
final class LearnedWordsRemovalTests: XCTestCase {
    /// A French dictionary that takes no English typo for a word; iOS's own takes "teh" for one.
    private final class FrenchChecker: TextChecking {
        func isWordValid(_ word: String) -> Bool { ["le", "chat"].contains(word.lowercased()) }
        func guesses(for word: String) -> [String] { [] }
        func completions(for prefix: String) -> [String] { [] }
    }

    private var directory: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var settings: TypingJournalSettings!
    private var target: FixtureTextTarget!
    private var now: TimeInterval = 200

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("learned-words-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        suiteName = "LearnedWordsRemovalTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        settings = TypingJournalSettings(defaults: defaults)
        settings.isEnabled = true
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func remove(_ word: String) {
        TypingJournal.removeLearnedWord(word, in: directory, settings: settings)
    }

    private func newJournal() -> TypingJournal {
        TypingJournal(directory: directory, settings: settings, saveInterval: 60)
    }

    /// A keyboard process of its own: its copy of the list and its journal, loaded now.
    private func keyboard(journal: TypingJournal?, learnsPerLanguage: Bool = false) -> FullKeyboardEngine {
        target = FixtureTextTarget()
        target.autocapitalizationType = UITextAutocapitalizationType.none
        let autocorrect = AutocorrectEngine(checker: SystemTextChecker(), learnedWords: LearnedWordsStore(defaults: defaults))
        autocorrect.learnsPerLanguage = learnsPerLanguage
        let engine = FullKeyboardEngine(suggestionExecution: .immediate, target: target, autocorrect: autocorrect)
        engine.width = 393
        engine.clock = { [unowned self] in now }
        engine.journal = journal
        engine.configureForField()
        return engine
    }

    private func type(_ text: String, on engine: FullKeyboardEngine) {
        for character in text {
            tap(character == " " ? .space : .character(String(character)), on: engine)
        }
    }

    private func tap(_ kind: KeyKind, on engine: FullKeyboardEngine) {
        let key = engine.layout.key(kind)!
        let center = CGPoint(x: key.frame.midX, y: key.frame.midY)
        engine.touchBegan(id: 1, at: center)
        engine.touchEnded(id: 1, at: center)
        now += 0.45
    }

    /// Types "teh", takes the correction back, and finishes it: how Hex learns to leave it alone.
    private func keepTeh(on engine: FullKeyboardEngine) throws {
        type("teh ", on: engine)
        XCTAssertEqual(target.text, "the ")
        tap(.delete, on: engine)
        engine.acceptSuggestion(try XCTUnwrap(engine.suggestions.first { $0.kind == .revert }))
        type(" teh ", on: engine)
        XCTAssertEqual(target.text, "teh teh ")
    }

    func testTheListIsAlphabeticalAndOnlyTheListInUse() {
        let shared = LearnedWordsStore(defaults: defaults)
        for word in ["zorblat", "teh", "émile", "Quorvex", "eliot"] { shared.learn(word) }
        XCTAssertEqual(settings.learnedWords, ["eliot", "émile", "quorvex", "teh", "zorblat"])

        shared.scoped(to: "fr").learn("quoi")
        XCTAssertFalse(settings.learnedWords.contains("quoi"), "off, only the shared list is in use")
    }

    func testTheListCoversEveryLanguageOnce() {
        settings.learnsPerLanguage = true
        let shared = LearnedWordsStore(defaults: defaults)
        shared.learn("teh")
        let english = shared.scoped(to: "en")
        let french = shared.scoped(to: "fr")
        english.learn("moonquill")
        french.learn("quoi")
        LearnedWordsStore.beginSession()
        french.recordStood("zephyrterm")

        XCTAssertEqual(settings.learnedWords, ["moonquill", "quoi", "teh"], "a word only on its way is not learned")
    }

    func testRemovingAWordLeavesTheOthers() {
        let store = LearnedWordsStore(defaults: defaults)
        for word in ["teh", "quorvex", "moonquill"] { store.learn(word) }
        remove("teh")
        XCTAssertEqual(settings.learnedWords, ["moonquill", "quorvex"])
        remove("moonquill")
        remove("quorvex")
        XCTAssertEqual(settings.learnedWords, [])
        XCTAssertEqual(LearnedWordsStore(defaults: defaults).words, [])
    }

    func testAKeyboardThatLoadedTheListBeforeTheRemovalNeverRestoresTheWord() {
        LearnedWordsStore(defaults: defaults).learn("teh")
        let running = LearnedWordsStore(defaults: defaults)
        XCTAssertEqual(running.words, ["teh"])

        remove("teh")
        running.learn("quorvex")

        XCTAssertEqual(LearnedWordsStore(defaults: defaults).words, ["quorvex"], "written back without the removed word")
        XCTAssertFalse(running.contains("teh"))
        XCTAssertEqual(running.takeRemoved(), ["teh"])
        XCTAssertEqual(running.takeRemoved(), [])

        running.recordExplicitKeep("teh")
        XCTAssertTrue(LearnedWordsStore(defaults: defaults).contains("teh"), "keeping it again learns it again")
    }

    func testAWordIsRemovedFromEveryLanguageWithItsCounts() {
        settings.learnsPerLanguage = true
        let shared = LearnedWordsStore(defaults: defaults)
        shared.learn("teh")
        let english = shared.scoped(to: "en")
        let french = shared.scoped(to: "fr")
        english.learn("zephyrterm")
        LearnedWordsStore.beginSession()
        french.recordStood("zephyrterm")

        remove("teh")
        remove("zephyrterm")

        french.learn("quoi")
        english.learn("moonquill")
        XCTAssertEqual(settings.learnedWords, ["moonquill", "quoi"])
        XCTAssertNil(french.pendingCounts(for: "zephyrterm"))
        XCTAssertEqual(shared.scoped(to: "de").words, [], "a language first used now doesn't get it from the shared list")
        settings.learnsPerLanguage = false
        XCTAssertEqual(settings.learnedWords, [], "nor does turning the switch off bring it back")
    }

    /// Everything that keeps a word uncorrected goes: the list, the journal's record that the
    /// correction was taken back, and what the running keyboard remembers of this session.
    func testARunningKeyboardCorrectsARemovedWordAgain() throws {
        let journal = newJournal()
        let engine = keyboard(journal: journal)
        try keepTeh(on: engine)
        journal.flush()
        XCTAssertEqual(settings.learnedWords, ["teh"])
        XCTAssertEqual(journal.typingLearning.rejected, ["teh"])

        remove("teh")

        type("teh ", on: engine)
        XCTAssertEqual(target.text, "teh teh the ")
        journal.flush()
        XCTAssertEqual(newJournal().typingLearning.rejected, [], "the keyboard's journal doesn't bring it back")
        XCTAssertEqual(settings.learnedWords, [])
    }

    /// With Learn how I type off a kept word is learned all the same, so it is listed and can go.
    func testAWordLearnedWithLearnHowITypeOffIsListedAndCanBeRemoved() throws {
        settings.isEnabled = false
        let engine = keyboard(journal: nil)
        try keepTeh(on: engine)
        XCTAssertEqual(settings.learnedWords, ["teh"])

        remove("teh")

        XCTAssertEqual(settings.learnedWords, [])
        type("teh ", on: engine)
        XCTAssertEqual(target.text, "teh teh the ")
    }

    func testAKeyboardStartedAfterTheRemovalCorrectsTheWord() throws {
        let journal = newJournal()
        try keepTeh(on: keyboard(journal: journal))
        journal.flush()

        let before = keyboard(journal: newJournal())
        type("teh ", on: before)
        XCTAssertEqual(target.text, "teh ", "learned")

        remove("teh")

        let after = keyboard(journal: newJournal())
        type("teh ", on: after)
        XCTAssertEqual(target.text, "the ")
    }

    /// The journal alone keeps a word uncorrected; the corrections turned down for other words,
    /// and the fixes, stay.
    func testOnlyTheRemovedWordsRejectionsLeaveTheJournal() {
        LearnedWordsStore(defaults: defaults).learn("teh")
        let journal = newJournal()
        journal.record(.undone, typed: "the", final: "Teh", language: "en")
        journal.record(.keptTyped, typed: "the", final: "teh", language: "fr")
        journal.record(.undone, typed: "and", final: "adn", language: "en")
        journal.record(.autocorrected, typed: "teh", final: "the", language: "en")
        journal.record(.undone, typed: "it's", final: "its", language: "en")
        journal.flush()
        XCTAssertEqual(journal.typingLearning.rejected, ["teh", "adn"])

        remove("teh")

        XCTAssertEqual(journal.typingLearning.rejected, ["adn"])
        XCTAssertEqual(journal.current.corrections.map(\.final), ["adn", "the", "its"])
    }

    func testARunningKeyboardThatLearnsEachLanguageSeparatelyCorrectsARemovedWordAgain() throws {
        settings.learnsPerLanguage = true
        let journal = newJournal()
        let engine = keyboard(journal: journal, learnsPerLanguage: true)
        engine.autocorrect.setPartner(.french, available: ["en_US", "fr_FR"], checker: FrenchChecker())
        try keepTeh(on: engine)
        journal.flush()
        XCTAssertEqual(settings.learnedWords, ["teh"])
        XCTAssertEqual(engine.autocorrect.partner?.suppressedInSession, ["teh"])

        remove("teh")

        type("teh ", on: engine)
        XCTAssertEqual(target.text, "teh teh the ")
        XCTAssertEqual(engine.autocorrect.partner?.suppressedInSession, [])
    }
}

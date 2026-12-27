import Foundation

/// The words Hex learned to leave alone and to read your taps as, bounded to 10,000 words /
/// 256 KiB per list in the App Group: a word you kept over an autocorrection (the first keep
/// persists words of three or more letters and known two-letter words; unknown two-letter
/// tokens require two keeps), or one no dictionary knows that you typed and left to stand in three
/// keyboard sessions. The sessions on the way (`Pending`) are counted beside the list while
/// Learn how I type is on, so they add up across keyboard processes (iOS ends the keyboard
/// between them more often than not); off, they live in the keyboard's memory and nothing
/// new is stored. Delete what Hex learned removes the words and the counts, and Typing insights
/// removes one word (`remove`); a keyboard that loaded them earlier drops its copy.
@MainActor
final class LearnedWordsStore {
    nonisolated static let defaultsKey = "keyboard.learnedWords"
    nonisolated static let scopedPrefix = defaultsKey + "."
    static let maxWords = 10_000
    static let maxBytes = 256 * 1024
    /// Keyboard sessions a word no dictionary knows is typed and left to stand in before it
    /// is learned: one slip left in a message is one session, the same one again in another
    /// is rare, and a third in a third is rarer than the word being yours.
    static let sessionsToLearn = 3
    /// Explicit keeps (in any session) before an unknown two-letter token is persisted.
    static let shortWordKeepsToLearn = 2
    /// Words on the way at most; past it the ones seen longest ago go first.
    static let maxPending = 300
    /// Removed words remembered for the keyboards running then; past it the oldest go first.
    static let maxRemoved = 100
    /// A word not typed for this many days starts over.
    static let pendingDays = 60

    /// A word on its way to the list: in how many sessions it stood, how many explicit keeps
    /// an unknown two-letter token has received, and the day it was last seen (days since 1970).
    /// No text around it, and no time of day.
    struct Pending: Codable, Equatable {
        var sessions = 0
        var keeps = 0
        var day = 0

        init(sessions: Int = 0, keeps: Int = 0, day: Int = 0) {
            self.sessions = sessions
            self.keeps = keeps
            self.day = day
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            sessions = try container.decodeIfPresent(Int.self, forKey: .sessions) ?? 0
            keeps = try container.decodeIfPresent(Int.self, forKey: .keeps) ?? 0
            day = try container.decodeIfPresent(Int.self, forKey: .day) ?? 0
        }
    }

    /// The keyboard session under way (`beginSession`): a word that stood counts once in each.
    private static var session = 0

    /// The keys met a field (the keyboard came up, or the field changed): a new session.
    static func beginSession() {
        session &+= 1
    }

    private let defaults: UserDefaults?
    /// The language this list belongs to (`Learn each language separately`); nil is the
    /// shared list every language uses while the experiment is off.
    private let language: String?
    private var storage: [String] = []
    private var wordSet: Set<String> = []
    private var pending: [String: Pending] = [:]
    /// The words already counted as standing in `countedSession`.
    private var counted: Set<String> = []
    private var countedSession = -1
    private var loadedAt = Date().timeIntervalSince1970
    /// The `TypingJournalSettings.wordsRemovedAt` this copy of the list has caught up with.
    private var syncedRemovedAt: TimeInterval
    /// Words removed since this copy was loaded, until `takeRemoved`.
    private var removed: Set<String> = []
    /// The time, for the day a pending word was last seen; tests and replays set their own.
    var now: () -> TimeInterval = { Date().timeIntervalSince1970 }

    init(defaults: UserDefaults? = KeyboardBridge.sharedDefaults, language: String? = nil) {
        self.defaults = defaults
        self.language = language
        syncedRemovedAt = TypingJournalSettings(defaults: defaults).wordsRemovedAt
        load()
    }

    /// This list's words for one language, made on first use and seeded from the shared list.
    func scoped(to language: String) -> LearnedWordsStore {
        let store = LearnedWordsStore(defaults: defaults, language: language)
        store.now = now
        return store
    }

    nonisolated static func key(for language: String) -> String {
        defaultsKey + "." + language
    }

    /// Whether `key` is a language's own list (`keyboard.learnedWords.<code>`) or a list's
    /// pending counts (`….pending`): everything Delete what Hex learned removes with the
    /// shared list.
    nonisolated static func isScopedKey(_ key: String) -> Bool {
        key.hasPrefix(scopedPrefix)
    }

    /// The learned words: the shared list's, and with `everyLanguage` (Learn each language
    /// separately) those of every language's own list too.
    static func allWords(in defaults: UserDefaults?, everyLanguage: Bool) -> Set<String> {
        guard let defaults else { return [] }
        let keys = everyLanguage ? storedKeys(in: defaults).filter { !$0.hasSuffix(pendingSuffix) } : [defaultsKey]
        return Set(keys.flatMap { decodeWords(defaults.data(forKey: $0)) ?? [] })
    }

    /// Takes one word out of the shared list and every language's, with its counts, whether or
    /// not Learn each language separately is on: a list not in use now would bring it back.
    /// Stamps the removal, so a keyboard that loaded the word drops it before it next writes.
    static func remove(_ raw: String, from defaults: UserDefaults?) {
        guard let defaults else { return }
        let word = raw.lowercased()
        for key in storedKeys(in: defaults) {
            let data = defaults.data(forKey: key)
            if key.hasSuffix(pendingSuffix) {
                guard let data, var counts = try? JSONDecoder().decode([String: Pending].self, from: data),
                      counts.removeValue(forKey: word) != nil else { continue }
                defaults.set(try? JSONEncoder().encode(counts), forKey: key)
            } else if let words = decodeWords(data), words.contains(word) {
                // An emptied list stays: a language without one starts from the shared list.
                defaults.set(try? encoder.encode(words.filter { $0 != word }), forKey: key)
            }
        }
        let settings = TypingJournalSettings(defaults: defaults)
        let removedAt = max(Date().timeIntervalSince1970, settings.wordsRemovedAt.nextUp)
        var removed = settings.removedWords
        removed[word] = removedAt
        if removed.count > maxRemoved {
            removed = Dictionary(uniqueKeysWithValues: removed.sorted { $0.value > $1.value }.prefix(maxRemoved).map { ($0.key, $0.value) })
        }
        settings.removedWords = removed
        settings.wordsRemovedAt = removedAt
    }

    /// The words removed in Typing insights since this was last asked, whether or not this list
    /// had them: the journal alone may have.
    func takeRemoved() -> Set<String> {
        syncExternalChanges()
        defer { removed = [] }
        return removed
    }

    private static let pendingSuffix = ".pending"

    private static func storedKeys(in defaults: UserDefaults) -> [String] {
        [defaultsKey] + defaults.dictionaryRepresentation().keys.filter(isScopedKey)
    }

    private static func decodeWords(_ data: Data?) -> [String]? {
        guard let data, data.count <= maxBytes else { return nil }
        return try? JSONDecoder().decode([String].self, from: data)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return encoder
    }

    private var storageKey: String {
        language.map { Self.key(for: $0) } ?? Self.defaultsKey
    }

    /// Where this list's pending counts are kept, under `scopedPrefix` so `isScopedKey` finds it.
    private var pendingKey: String {
        storageKey + Self.pendingSuffix
    }

    var words: [String] {
        syncExternalChanges()
        return storage
    }

    func contains(_ word: String) -> Bool {
        syncExternalChanges()
        return wordSet.contains(word.lowercased())
    }

    /// The count of a word on its way, for tests and Settings; nil when there is none.
    func pendingCounts(for word: String) -> Pending? {
        syncExternalChanges()
        readPending()
        return pending[word.lowercased()]
    }

    /// Records an explicit keep (via `"quoted"` chip or Backspace-revert). Words of three or
    /// more letters and known two-letter words persist on the first keep; an unknown two-letter
    /// token requires `shortWordKeepsToLearn` keeps (in any session) before being learned.
    /// Returns true when the word is in the learned list after this call.
    @discardableResult
    func recordExplicitKeep(_ raw: String, isKnown: Bool = false) -> Bool {
        syncExternalChanges()
        let key = raw.lowercased()
        guard key.count >= 2, key.count <= 40 else { return false }
        guard !wordSet.contains(key) else { return true }
        if key.count >= 3 || isKnown {
            learn(key)
            return true
        }
        readPending()
        var entry = pending[key] ?? Pending()
        entry.keeps += 1
        entry.day = today
        pending[key] = entry
        guard entry.keeps >= Self.shortWordKeepsToLearn else {
            writePending()
            return false
        }
        learn(key)
        return true
    }

    /// Whether `recordStood` would count `raw` now: not learned yet, and not counted in this
    /// session already.
    func countsStanding(_ raw: String) -> Bool {
        syncExternalChanges()
        let key = raw.lowercased()
        guard key.count >= 2, key.count <= 40, !wordSet.contains(key) else { return false }
        syncSession()
        return !counted.contains(key)
    }

    /// Records that `raw`, a word no dictionary knows, was typed as it is and left to stand:
    /// once a session, however often it is typed in it. True when that made it a learned word.
    @discardableResult
    func recordStood(_ raw: String) -> Bool {
        guard countsStanding(raw) else { return false }
        let key = raw.lowercased()
        counted.insert(key)
        readPending()
        var entry = pending[key] ?? Pending()
        entry.sessions += 1
        entry.day = today
        pending[key] = entry
        guard entry.sessions >= Self.sessionsToLearn else {
            writePending()
            return false
        }
        learn(key)
        return true
    }

    /// `raw` stood but doesn't count (it looks like a slip): nothing asks about it again
    /// this session.
    func passOver(_ raw: String) {
        syncSession()
        counted.insert(raw.lowercased())
    }

    func learn(_ raw: String) {
        syncExternalChanges()
        let key = raw.lowercased()
        guard !key.isEmpty, !wordSet.contains(key) else { return }
        // A learned word is no longer on its way, however it got here.
        readPending()
        let wasPending = pending.removeValue(forKey: key) != nil
        storage.append(key)
        wordSet.insert(key)
        while storage.count > Self.maxWords {
            let evicted = storage.removeFirst()
            wordSet.remove(evicted)
        }
        save()
        if wasPending { writePending() }
    }

    private var today: Int {
        Int((now() / 86_400).rounded(.down))
    }

    private func syncSession() {
        guard countedSession != Self.session else { return }
        countedSession = Self.session
        counted.removeAll(keepingCapacity: true)
    }

    /// Catches up with what Settings did to the stored list since this copy was loaded. Every
    /// change here is written at once, so the stored list is never behind this one.
    private func syncExternalChanges() {
        dropIfErased()
        let settings = TypingJournalSettings(defaults: defaults)
        let removedAt = settings.wordsRemovedAt
        guard removedAt > syncedRemovedAt else { return }
        removed.formUnion(settings.removedWords.filter { $0.value > syncedRemovedAt }.keys)
        syncedRemovedAt = removedAt
        storage = []
        wordSet = []
        load()
    }

    private func dropIfErased() {
        let erasedAt = TypingJournalSettings(defaults: defaults).erasedAt
        guard erasedAt > loadedAt else { return }
        storage = []
        wordSet = []
        pending = [:]
        counted = []
        loadedAt = erasedAt
    }

    private func load() {
        loadWords()
        readPending()
    }

    private func loadWords() {
        if let decoded = Self.decodeWords(defaults?.data(forKey: storageKey)) {
            storage = Array(decoded.suffix(Self.maxWords))
            wordSet = Set(storage)
            return
        }
        guard language != nil else { return }
        // A language's list starts with the shared words, and remembers that it was made so a
        // later shared keep doesn't leak into it.
        if let decoded = Self.decodeWords(defaults?.data(forKey: Self.defaultsKey)) {
            storage = Array(decoded.suffix(Self.maxWords))
            wordSet = Set(storage)
        }
        save()
    }

    private func save() {
        guard let defaults else { return }
        // Keep the newest suffix in one pass. Include JSON quotes, separators and escapes
        // before encoding, rather than re-encoding the whole list for each evicted word.
        var bytes = 2 // []
        var kept = 0
        for word in storage.reversed() {
            let cost = 2 + (kept == 0 ? 0 : 1) + word.utf8.reduce(0) { size, byte in
                switch byte {
                case 0..<32: size + 6 // Conservative: budget a six-byte Unicode escape for every control byte.
                case 34, 92: size + 2
                default: size + 1
                }
            }
            guard bytes + cost <= Self.maxBytes else { break }
            bytes += cost
            kept += 1
        }
        if kept < storage.count {
            storage.removeFirst(storage.count - kept)
            wordSet = Set(storage)
        }
        guard let data = try? Self.encoder.encode(storage), data.count <= Self.maxBytes else { return }
        defaults.set(data, forKey: storageKey)
    }

    /// Whether the counts on the way outlive this keyboard process: only while Learn how I
    /// type is on (Privacy).
    private var storesPending: Bool {
        TypingJournalSettings(defaults: defaults).isEnabled
    }

    /// Takes the counts as stored (another keyboard process may have added to them), less the
    /// stale ones. Without an App Group, or with Learn how I type off, they live in this
    /// process only.
    private func readPending() {
        guard let defaults, storesPending else { return }
        guard let data = defaults.data(forKey: pendingKey), data.count <= Self.maxBytes,
              let decoded = try? JSONDecoder().decode([String: Pending].self, from: data) else {
            pending = [:]
            return
        }
        let oldest = today - Self.pendingDays
        pending = decoded.filter { $0.value.day >= oldest && !wordSet.contains($0.key) }
    }

    private func writePending() {
        if pending.count > Self.maxPending {
            // The ones seen longest ago go first; among those, the ones with the fewest sessions.
            let ranked = pending.sorted {
                ($0.value.day, $0.value.keeps, $0.value.sessions, $1.key) > ($1.value.day, $1.value.keeps, $0.value.sessions, $0.key)
            }
            pending = Dictionary(uniqueKeysWithValues: ranked.prefix(Self.maxPending).map { ($0.key, $0.value) })
        }
        guard let defaults, storesPending else { return }
        if pending.isEmpty {
            defaults.removeObject(forKey: pendingKey)
        } else if let data = try? JSONEncoder().encode(pending) {
            defaults.set(data, forKey: pendingKey)
        }
    }
}
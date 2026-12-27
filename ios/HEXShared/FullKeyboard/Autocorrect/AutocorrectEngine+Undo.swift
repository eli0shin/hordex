import Foundation

/// Undoing an autocorrection, and keeping a word over one. An undo puts back what you typed and
/// leaves it alone where it stands (`PutBack`), so space or the next word doesn't correct it
/// again; typed anywhere else, the word is corrected as before. The third undo of the same
/// correction learns the word (`LearnedWordsStore.recordUndo`). Tapping the word in the strip
/// keeps it at once.
@MainActor
extension AutocorrectEngine {
    /// Words an undo put back, and the text before them.
    struct PutBack: Equatable {
        static let limit = 16

        let lead: String
        let words: String

        /// Whether `before` ends right after one of the words, with the same text before it.
        /// Hosts give a window of a long text, so only its end is compared
        /// (`AppliedCorrection.anchorTail`).
        func holdsWord(endingAt before: String) -> Bool {
            let tail = AppliedCorrection.anchorTail
            return words.indices.contains { index in
                let end = words.index(after: index)
                guard words[index].isLetter, end == words.endIndex || !(words[end].isLetter || words[end] == "'") else { return false }
                let text = lead + words[..<end]
                return text.count >= tail && before.count >= tail ? text.suffix(tail) == before.suffix(tail) : text == before
            }
        }

        /// Whether `text`, the field's, still has something of the words after `lead`. Once they
        /// are gone (deleted, or sent), the same words typed there are new ones.
        func stands(in text: String) -> Bool {
            let tail = AppliedCorrection.anchorTail
            let start = lead.suffix(tail) + words.prefix(1)
            return lead.count >= tail ? text.contains(start) : text.hasPrefix(start)
        }
    }

    /// You took `changes` back, which left `words` after the text `lead`.
    func tookBack(_ changes: [AppliedCorrection.Change], leaving words: String, after lead: String) {
        guard !changes.isEmpty else { return }
        let place = PutBack(lead: lead, words: words)
        putBack.removeAll { $0 == place }
        putBack = (putBack + [place]).suffix(PutBack.limit)
        var counted: [AppliedCorrection.Change] = []
        for change in changes where !change.wasUndone {
            let isSame: (AppliedCorrection.Change) -> Bool = {
                $0.from.lowercased() == change.from.lowercased() && $0.to.lowercased() == change.to.lowercased()
            }
            // Between "its" and "it's" an undo only leans the choice (`TypingLearning.apostropheLean`).
            guard !counted.contains(where: isSame), !TypingLearning.isApostrophePair(change.from, change.to) else { continue }
            counted.append(change)
            if learnedWords.recordUndo(change.from, of: change.to) { learnedWordsChanged() }
        }
    }

    /// Whether the word `before` ends with is one an undo put back there.
    func isPutBack(_ before: String?) -> Bool {
        guard !putBack.isEmpty, let before else { return false }
        return putBack.contains { $0.holdsWord(endingAt: before) }
    }

    /// `text` is all the host shows of the field now.
    func forgetPutBack(missingFrom text: String) {
        putBack.removeAll { !$0.stands(in: text) }
    }

    /// You tapped `word`, as you typed it, over its correction.
    func suppressAndKeep(_ word: String) {
        let lower = word.lowercased()
        suppressedInSession.insert(lower)
        let isKnown = lower.count == 2 && isKnownTwoLetterForKeep(lower)
        // Session-only keep for "its"/"it's"; persistent lean lives in TypingLearning.apostropheLean.
        if TypingLearning.apostropheKey(lower) == nil, learnedWords.recordExplicitKeep(word, isKnown: isKnown) {
            learnedWordsChanged()
        }
        // The partner never learns this keep itself; it only drops its copy of your words.
        partner?.suppressedInSession.insert(lower)
    }

    private func isKnownTwoLetterForKeep(_ lower: String) -> Bool {
        knowsAsTyped(lower) || hasTwoLetterNameEvidence(lower)
            || workingPartner?.knowsAsTyped(lower) == true
            || workingPartner?.hasTwoLetterNameEvidence(lower) == true
    }
}

@MainActor
extension FullKeyboardEngine {
    /// Drops what undos put back once the field no longer has it.
    func syncPutBack() {
        guard !autocorrect.putBack.isEmpty, ownEditDepth == 0 else { return }
        let rest = (target.selectedText ?? "") + (target.documentContextAfterInput ?? "")
        autocorrect.forgetPutBack(missingFrom: (typingContext ?? "") + SmartPunctuation.plain(rest))
    }
}

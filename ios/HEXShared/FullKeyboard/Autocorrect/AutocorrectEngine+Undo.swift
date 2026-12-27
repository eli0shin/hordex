import Foundation

/// Undoing an autocorrection, and keeping a word over one. An undo puts back what you typed and
/// leaves it alone where it stands (`PutBack`), so space or the next word doesn't correct it
/// again, even erased and typed there again; typed anywhere else, the word is corrected as
/// before. The third undo of the same correction learns the word
/// (`LearnedWordsStore.recordUndo`). Tapping the word in the strip keeps it at once.
@MainActor
extension AutocorrectEngine {
    /// The field's text around the cursor.
    struct FieldText: Equatable {
        var before: String
        var selected: String
        var after: String
    }

    /// Words an undo put back, and the text before them.
    struct PutBack: Equatable {
        static let limit = 16

        private(set) var lead: String
        let words: String
        /// What the undo took back.
        let changes: [AppliedCorrection.Change]

        /// The words as a correction already undone: erased and typed again there, they stay
        /// (`noteDeleteAcrossCorrection`).
        var correction: AppliedCorrection {
            AppliedCorrection(original: words, corrected: words, changes: changes, anchor: lead + words)
        }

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

        /// Whether the cursor is where the words began and they aren't after it: they were erased
        /// or sent. Typing them there again always passes here.
        func isGone(from field: FieldText) -> Bool {
            correction.suffixAfterPrefix(in: field.before)?.isEmpty == true
                && !(field.selected + field.after).hasPrefix(words.prefix(1))
        }

        /// The text at the cursor changed from `old` to `new`: before the words, it is part of
        /// `lead` now.
        mutating func follow(_ old: FieldText, to new: FieldText) {
            let tail = AppliedCorrection.anchorTail
            var ahead: Substring
            if old.before.count < tail {
                guard lead.hasPrefix(old.before) else { return }
                ahead = lead.dropFirst(old.before.count)
            } else {
                guard let range = lead.range(of: old.before.suffix(tail), options: .backwards) else { return }
                ahead = lead[range.upperBound...]
            }
            guard ahead.hasPrefix(old.selected) else { return }
            ahead = ahead.dropFirst(old.selected.count)
            let next = String(ahead) + String(words.prefix(1))
            guard new.after.hasPrefix(next) || next.hasPrefix(new.after) else { return }
            lead = new.before + String(ahead)
        }
    }

    /// You took `changes` back, which left `words` after the text `lead`.
    func tookBack(_ changes: [AppliedCorrection.Change], leaving words: String, after lead: String) {
        guard !changes.isEmpty else { return }
        let undone = changes.map { change in
            var change = change
            change.wasUndone = true
            return change
        }
        putBack.removeAll { $0.lead == lead && $0.words == words }
        putBack = (putBack + [PutBack(lead: lead, words: words, changes: undone)]).suffix(PutBack.limit)
        putBackField = nil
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

    /// Keeps up with the field: edits before what undos put back move it, and what is gone is
    /// forgotten.
    func syncPutBack(with field: FieldText) {
        // The text after the cursor stays the same through an edit, not through a move.
        if let old = putBackField, old.before != field.before, !field.after.isEmpty, old.after == field.after {
            for index in putBack.indices { putBack[index].follow(old, to: field) }
        }
        putBack.removeAll { $0.isGone(from: field) }
        putBackField = field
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
    /// Before and after every edit, and when the host reports one or a move
    /// (`AutocorrectEngine.syncPutBack`).
    func syncPutBack() {
        guard !autocorrect.putBack.isEmpty, ownEditDepth == 0, deleteSlide == nil else { return }
        autocorrect.syncPutBack(with: .init(
            before: typingContext ?? "",
            selected: SmartPunctuation.plain(target.selectedText ?? ""),
            after: SmartPunctuation.plain(target.documentContextAfterInput ?? "")
        ))
    }
}

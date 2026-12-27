import UIKit

/// A field that gets no suggestions (a terminal, a number pad, a web address) has no bar
/// above the keys, as on Apple's keyboard, and the keyboard is shorter by it. Neither has Pi's
/// prompt in Horde, though words are corrected in it (`FullKeyboardEngine+PiPrompt`). It offers no
/// Undo dictation or Paste (Eli, 2026-12-25). A notice (why dictation can't start, the Full Access
/// hint) is a card over row 1's keys until it is used, its time is up, or a key is typed, so the
/// keyboard never changes height.
@MainActor
extension FullKeyboardView {
    /// What the card over row 1 says.
    struct NoticeCard: Equatable {
        var fullAccessHint = false
        var notice: KeyboardStripNotice?
        var status: String?

        var isEmpty: Bool { self == NoticeCard() }
    }

    /// Whether the bar has suggestions, or something in their place, to hold here: a field
    /// typed in words that takes autocorrection, one whose sign-in or code only Apple's keyboard
    /// can fill (the bar has the way to it), the emoji search, and any field with Settings › Labs ›
    /// Tools in the bar on. Hide word suggestions keeps the bar, for the word a correction
    /// replaced. A floating iPad keyboard keeps its bar everywhere, for the Hex key in it.
    var wantsBar: Bool {
        if engine.pad == .floating || routedTarget.isSearching || stripView.tools != nil { return true }
        let target = engine.target
        if target.isPiPrompt { return false }
        if KeyboardClipboardTracker.expectsLogin(textContentType: target.textContentType)
            || KeyboardClipboardTracker.expectsCode(
                textContentType: target.textContentType, keyboardType: target.keyboardType,
                autocorrectionType: target.autocorrectionType
            ) { return true }
        return engine.field.takesWords && target.autocorrectionType != .no
    }

    /// The bar comes or goes with the field: the host is asked for the new height.
    func syncBar() {
        let shows = wantsBar
        guard engine.showsBar != shows else { return }
        plane.cancelAllTouches()
        dismissStyleMenu()
        engine.showsBar = shows
        setNeedsLayout()
        onPreferredHeightChange?()
    }

    /// Shows what the bar would have said as the card, or takes it away with a bar there.
    func refreshNoticeCard(_ card: NoticeCard) {
        let noBar = !engine.showsBar
        if card.isEmpty || !noBar { putAwayCard = nil }
        let shown = noBar && card != putAwayCard ? card : NoticeCard()
        noticeCard = shown
        stripView.showsCard = !shown.isEmpty
        if noBar {
            stripView.update(
                suggestions: [], showsUndo: false, statusText: shown.status,
                fullAccessHint: shown.fullAccessHint, notice: shown.notice
            )
        }
        syncCoveredRows()
    }

    /// Typing puts the card away: row 1's keys are under it.
    func putAwayNoticeCard() {
        guard !engine.showsBar, !noticeCard.isEmpty else { return }
        putAwayCard = noticeCard
        refreshStrip()
    }

    /// The rows the keys give up: row 1 under a card or a selection's actions, the bottom row
    /// while you dictate there.
    func syncCoveredRows() {
        var rows: Set<Int> = []
        if !engine.showsBar, !noticeCard.isEmpty || engine.selectionPresentation != nil { rows.insert(0) }
        if showsRecording, engine.layout.recordingRow != nil { rows.insert(3) }
        plane.cover(rows: rows, animated: true)
    }
}

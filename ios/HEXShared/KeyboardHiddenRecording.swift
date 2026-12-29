import Foundation

/// An in-keyboard recording through iOS hiding its keyboard. As a phone turns, opens or closes, iOS
/// may hide the keyboard and show it again a moment later, or show a new one, and tells the
/// keyboard nothing that sets this apart from being put away. So the microphone stays open for
/// `comesBackWithin` and what it hears is kept apart: a keyboard that is back by then goes on
/// with the same recording, nothing missing, and one that isn't was put away, and its recording
/// ends where it hid.
nonisolated struct KeyboardHiddenRecording: Equatable, Sendable {
    /// iOS brought it back after 0.5 to 2.4 s in the iPhone Duo simulator.
    static let comesBackWithin: TimeInterval = 3

    enum Hiding: Equatable, Sendable {
        case waits
        case ends
        /// iOS says a keyboard put away disappears twice.
        case alreadyHidden
    }

    /// When the keyboard hid; nil while it shows.
    private(set) var hiddenAt: TimeInterval?
    /// The hidden keyboard's place in the order keyboards appeared.
    private var appearance = 0
    private var heard: [Data] = []

    /// The keyboard hid. With its app in the background, or the screen locked, iOS suspends it
    /// soon and it won't be back in a moment: the recording ends at once.
    mutating func hide(at now: TimeInterval, appearance: Int, appInBackground: Bool) -> Hiding {
        guard hiddenAt == nil else { return .alreadyHidden }
        guard !appInBackground else { return .ends }
        hiddenAt = now
        self.appearance = appearance
        return .waits
    }

    /// Whether the keyboard that appeared as `appearance` may go on with it: only one that came
    /// after. iOS can leave an earlier keyboard under another (`KeyboardsOnScreen`), where nobody
    /// could reach Done.
    func mayGoOn(in appearance: Int) -> Bool {
        hiddenAt != nil && appearance > self.appearance
    }

    /// `chunk` was just heard: returned for the recording, or kept while the keyboard is hidden.
    mutating func hear(_ chunk: Data) -> Data? {
        guard hiddenAt != nil else { return chunk }
        heard.append(chunk)
        return nil
    }

    /// The keyboard is back: the audio since it hid, for the recording. Nil if it wasn't hidden.
    mutating func comeBack() -> [Data]? {
        guard hiddenAt != nil else { return nil }
        defer { self = Self() }
        return heard
    }

    /// How long a recording that ends at `now` lasted: up to where its keyboard hid, if it did.
    func length(from startedAt: TimeInterval, to now: TimeInterval) -> TimeInterval {
        max(0, (hiddenAt ?? now) - startedAt)
    }
}

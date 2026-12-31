import CoreGraphics
import Foundation

/// How Hordex and Horde, a terminal app, tell each other about text selected in a terminal.
/// `docs/hordex-protocol.md` in `eli0shin/horde` describes it, and both repositories test against
/// the same examples (`hordex-protocol-v1.json`).
nonisolated enum HordeSelectionProtocol {
    static let version = 1
    static let start: Character = "\u{10FFFD}"
    static let end: Character = "\u{10FFFC}"
}

/// What Horde's text box says it is: the words after `com.eli0shin.horde` in its content type.
/// A newer Horde may add words, so ones not known here are left out of account.
nonisolated struct HordeField: Equatable, Sendable {
    private static let name = "com.eli0shin.horde"
    private static let selection = "selection"
    private let words: [Substring]

    init?(contentType: String?) {
        guard let contentType, contentType.hasPrefix(Self.name + ".") else { return nil }
        words = contentType.dropFirst(Self.name.count).split(separator: ".")
    }

    /// Pi's prompt, or the answer to a question.
    var isPrompt: Bool { words.contains("prompt") }

    /// Text is selected in the terminal, which is never the text around the cursor.
    var hasTerminalSelection: Bool { words.contains(Substring(Self.selection)) }

    /// `contentType` as it is with nothing selected, so a selection doesn't read as another field.
    static func withoutSelection(_ contentType: String?) -> String? {
        guard let field = HordeField(contentType: contentType), field.hasTerminalSelection else { return contentType }
        let rest = field.words.filter { $0 != Substring(selection) }
        return rest.isEmpty ? nil : ([Substring(name)] + rest).joined(separator: ".")
    }
}

/// Where both thumbs' ends are, since their drag began. Each message says all of it, so a lost one
/// costs nothing.
nonisolated struct TerminalDragMessage: Equatable, Sendable {
    struct Thumbs: OptionSet, Sendable {
        let rawValue: Int
        static let left = Thumbs(rawValue: 1)
        static let right = Thumbs(rawValue: 2)
    }

    /// 0 to 9999.
    var drag: Int
    /// The thumbs that are down. None: the drag is over.
    var thumbs: Thumbs
    /// How far the selection's start and end went, in points.
    var start: CGVector
    var end: CGVector

    var text: String {
        let moved = [start.dx, start.dy, end.dx, end.dy].map(Self.tenths)
        let fields = [HordeSelectionProtocol.version, drag, thumbs.rawValue] + moved
        return "\(HordeSelectionProtocol.start)\(fields.map(String.init).joined(separator: ";"))\(HordeSelectionProtocol.end)"
    }

    private static func tenths(_ points: CGFloat) -> Int {
        Int(min(max(points * 10, -999_999), 999_999).rounded())
    }
}

extension KeyboardTextTarget {
    var hordeField: HordeField? { HordeField(contentType: textContentType?.rawValue) }

    /// iOS adds a drag's messages to its own copy of the field's text until Horde corrects it. Until
    /// then what it reports isn't the text.
    var showsTerminalDrag: Bool {
        guard hordeField != nil, let before = documentContextBeforeInput else { return false }
        return before.contains(HordeSelectionProtocol.end) || before.contains(HordeSelectionProtocol.start)
    }
}

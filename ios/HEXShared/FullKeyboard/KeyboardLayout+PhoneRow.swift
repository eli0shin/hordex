import CoreGraphics

/// An iPhone's bottom row: Apple's own, with the Hex key where Apple's dictation key is on the
/// Duo, just left of return.
nonisolated extension KeyboardLayout {
    struct BottomRowKey: Equatable, Sendable {
        let kind: KeyKind
        let x: CGFloat
        let width: CGFloat
        let label: String
    }

    /// Return and the Hex key keep one place in every field and on every page. An email, URL or
    /// web search field's own keys stand left of the Hex key, and the space bar takes what's left.
    ///
    /// Apple's keys stand on row 1's columns (`letterWidth` and a gap apart): upright on an iPhone
    /// return starts at the middle of m, and 123, globe and emoji share the width up to z's right
    /// edge; turned and on the Duo folded (`bottomRowReturnColumn`) they take a column each. On
    /// the Duo unfolded they have widths of their own (`bottomRowKeyWidths`). An iPhone's Apple
    /// keyboard has its dictation key below the keys, where no other keyboard can draw, so there
    /// the Hex key's column comes out of the space bar.
    static func phoneBottomRow(
        metrics m: KeyboardMetrics,
        left: CGFloat,
        right: CGFloat,
        letterWidth: CGFloat,
        modifierWidth: CGFloat,
        field: KeyboardFieldKind,
        includingPeriod: Bool,
        pageKey: (kind: KeyKind, label: String),
        showsGlobe: Bool,
        showsEmoji: Bool
    ) -> [BottomRowKey] {
        let pitch = letterWidth + m.gap
        let hexWidth = m.bottomRowKeyWidths?.small ?? letterWidth
        let returnX = if let widths = m.bottomRowKeyWidths {
            right - widths.returnKey
        } else {
            left + (m.bottomRowReturnColumn ?? 7.5) * pitch
        }

        var leading: [(kind: KeyKind, label: String)] = [pageKey]
        if showsGlobe { leading.append((.globe, "globe")) }
        if showsEmoji { leading.append((.emoji, "emoji")) }
        let widths: [CGFloat]
        if let own = m.bottomRowKeyWidths {
            widths = [showsGlobe ? own.small : own.returnKey] + leading.dropFirst().map { _ in own.small }
        } else if m.bottomRowReturnColumn != nil {
            let first = showsGlobe ? 1 : m.bottomRowLeadColumn ?? 1
            widths = [first * pitch - m.gap] + leading.dropFirst().map { _ in letterWidth }
        } else if !field.takesWords {
            // An email or URL field's two keys leave no room for a wide 123.
            widths = leading.map { _ in modifierWidth }
        } else {
            // Beside a globe (a Home-button iPhone's) the emoji key takes the next column.
            let sharing = showsGlobe ? min(2, leading.count) : leading.count
            let shared = (2.5 * pitch - CGFloat(sharing) * m.gap) / CGFloat(sharing)
            widths = leading.indices.map { $0 < sharing ? shared : letterWidth }
        }

        var row: [BottomRowKey] = []
        var x = left
        for (key, width) in zip(leading, widths) {
            row.append(BottomRowKey(kind: key.kind, x: x, width: width, label: key.label))
            x += width + m.gap
        }
        let spaceX = x

        var trailing = [
            BottomRowKey(kind: .hex, x: returnX - m.gap - hexWidth, width: hexWidth, label: "hex"),
            BottomRowKey(kind: .returnKey, x: returnX, width: right - returnX, label: "return"),
        ]
        for (kind, width, label) in field.keysRightOfSpace(width: hexWidth, includingPeriod: includingPeriod).reversed() {
            trailing.insert(BottomRowKey(kind: kind, x: trailing[0].x - m.gap - width, width: width, label: label), at: 0)
        }
        row.append(BottomRowKey(kind: .space, x: spaceX, width: max(letterWidth, trailing[0].x - m.gap - spaceX), label: "space"))
        return row + trailing
    }
}

import UIKit

/// Thumbs that move the ends of a selection in Horde's terminal (Settings › Labs › Two-thumb
/// selection). Horde has the selection and shows it, so nothing shows in the strip.
@MainActor
struct TerminalDrag {
    enum End { case start, end }

    struct Thumb {
        /// Nil until a second thumb lands and it's known which is further left.
        var end: End?
        var path: [TrackpadCursor.Sample]
        var heading: TrackpadCursor.Heading
        /// How far it went up or down while it may have been turning to go along, which Horde isn't
        /// told until that's clear.
        var held: CGFloat = 0

        init(at point: CGPoint, time: TimeInterval) {
            path = [TrackpadCursor.Sample(time: time, point: point)]
            heading = TrackpadCursor.Heading(at: point)
        }
    }

    var thumbs: [Int: Thumb] = [:]
    /// Nil until the second thumb lands. One thumb alone says nothing.
    var number: Int?
    var moved: (start: CGVector, end: CGVector) = (.zero, .zero)
    var sent: String?
    /// The selection went while the thumbs were down: they do nothing until they lift.
    var isOver = false
}

@MainActor
extension FullKeyboardEngine {
    /// Whether holding the space bar moves a terminal's selection.
    var takesTerminalDrag: Bool {
        trackpadSelectionState.enabled && !holdSpaceDictates && terminalIsSelected
    }

    var isTerminalDragActive: Bool { trackpadSelectionState.terminalDrag != nil }

    private var terminalIsSelected: Bool { target.hordeField?.hasTerminalSelection == true }

    /// The space bar was held, by one thumb or with another down as well. From here none of them
    /// types.
    func beginTerminalDrag(_ fingers: [(id: Int, point: CGPoint)]) {
        commitHangulComposition()
        touches.keys.forEach { dropKey(forTouch: $0) }
        trackpadSelectionState.terminalDrag = TerminalDrag()
        trackpadSelectionState.onHaptic?(TrackpadHapticEvent(kind: .latch, timestamp: clock()))
        fingers.forEach { landTerminalThumb(id: $0.id, at: $0.point) }
    }

    /// Undoes what a key did as it went down, and forgets its touch.
    private func dropKey(forTouch id: Int) {
        if activeAccentTouchID == id {
            activeAccentMenu = nil
            activeAccentTouchID = nil
        }
        guard let touch = touches[id] else { return }
        removeSelectionTouch(id)
        if touch.key.kind == .shift { shift.reset() }
        if let layer = touch.returnLayer {
            layerState.switchTo(layer)
            if layer == .letters, shift.state != .locked { shift.reset() }
            rebuildLayout(cause: "terminal_drag")
        }
        refreshAutoCapitalization()
    }

    /// A thumb landed: the second one settles which has which end, and one that comes back takes
    /// the end it left.
    @discardableResult
    func landTerminalThumb(id: Int, at point: CGPoint) -> Bool {
        guard var drag = trackpadSelectionState.terminalDrag else { return false }
        guard drag.thumbs.count < 2 else { return true }
        var thumb = TerminalDrag.Thumb(at: point, time: clock())
        if let (otherID, other) = drag.thumbs.first {
            if let taken = other.end {
                thumb.end = taken == .start ? .end : .start
            } else if let at = other.path.last?.point {
                thumb.end = point.x < at.x ? .start : .end
                drag.thumbs[otherID]?.end = point.x < at.x ? .end : .start
            }
            if drag.number == nil {
                drag.number = trackpadSelectionState.nextTerminalDrag
                trackpadSelectionState.nextTerminalDrag = (trackpadSelectionState.nextTerminalDrag + 1) % 10_000
                typingLog?.ui("terminal_drag_start", [TypingLogField("id", .int(id))])
            }
        }
        drag.thumbs[id] = thumb
        trackpadSelectionState.terminalDrag = drag
        sendTerminalDrag()
        onChange?()
        return true
    }

    /// Moves a thumb's end as far as the trackpad moves the cursor, and to another line only as the
    /// trackpad does. `sendTerminalDrag` tells Horde.
    func moveTerminalThumb(id: Int, to point: CGPoint, time: TimeInterval?) -> Bool {
        guard var drag = trackpadSelectionState.terminalDrag else { return false }
        guard var thumb = drag.thumbs[id], let last = thumb.path.last else { return true }
        let sample = TrackpadCursor.Sample(time: time ?? clock(), point: point)
        thumb.path = sample.time > last.time ? thumb.path.suffix(7) + [sample] : [sample]
        let gain = TrackpadCursor.gain(speed: TrackpadCursor.speed(along: thumb.path))
        thumb.heading.move(to: point)
        let dx = (point.x - last.point.x) * gain
        thumb.held = thumb.heading.isVertical ? thumb.held + (point.y - last.point.y) * gain : 0
        let dy = thumb.heading.isTurning ? 0 : thumb.held
        thumb.held -= dy
        switch thumb.end {
        case .start:
            drag.moved.start.dx += dx
            drag.moved.start.dy += dy
        case .end:
            drag.moved.end.dx += dx
            drag.moved.end.dy += dy
        case nil:
            break
        }
        drag.thumbs[id] = thumb
        trackpadSelectionState.terminalDrag = drag
        return true
    }

    func liftTerminalThumb(id: Int) -> Bool {
        guard let drag = trackpadSelectionState.terminalDrag else { return false }
        guard drag.thumbs[id] != nil else { return true }
        trackpadSelectionState.terminalDrag?.thumbs[id] = nil
        sendTerminalDrag()
        if trackpadSelectionState.terminalDrag?.thumbs.isEmpty == true { endTerminalDrag() }
        onChange?()
        return true
    }

    /// The keys lost their fingers: Horde is told the drag is over while it's still there to hear.
    func dropTerminalDrag() {
        guard isTerminalDragActive else { return }
        trackpadSelectionState.terminalDrag?.thumbs = [:]
        sendTerminalDrag()
        endTerminalDrag()
    }

    private func endTerminalDrag() {
        let drag = trackpadSelectionState.terminalDrag
        trackpadSelectionState.terminalDrag = nil
        guard let drag, drag.number != nil else { return }
        typingLog?.ui("terminal_drag_end", [TypingLogField("selection_gone", .bool(drag.isOver))])
    }

    /// Tells Horde where the thumbs are, if that changed. Whether it still has a selection is
    /// checked every time, as the text would go into whatever field has the cursor.
    func sendTerminalDrag() {
        guard var drag = trackpadSelectionState.terminalDrag, let number = drag.number, !drag.isOver else { return }
        guard terminalIsSelected else {
            trackpadSelectionState.terminalDrag?.isOver = true
            return
        }
        var down: TerminalDragMessage.Thumbs = []
        for thumb in drag.thumbs.values {
            down.insert(thumb.end == .start ? .left : .right)
        }
        let text = TerminalDragMessage(drag: number, thumbs: down, start: drag.moved.start, end: drag.moved.end).text
        guard text != drag.sent else { return }
        drag.sent = text
        trackpadSelectionState.terminalDrag = drag
        withOwnEdit { target.insertText(text) }
    }
}

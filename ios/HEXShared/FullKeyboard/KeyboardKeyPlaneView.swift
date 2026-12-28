import UIKit

/// Draws the keys and turns touches into `FullKeyboardEngine` calls. The Hex and globe
/// keys are real controls laid over their slots by `FullKeyboardView`; this view only
/// draws the globe's keycap and leaves the Hex slot empty.
@MainActor
final class KeyboardKeyPlaneView: UIView {
    let engine: FullKeyboardEngine
    var palette = FullKeyboardPalette(isDark: false) {
        didSet {
            guard palette != oldValue else { return }
            swipe?.trail.palette = palette
            setNeedsDisplay()
        }
    }
    var returnStyle = ReturnKeyStyle(.default) { didSet { if returnStyle != oldValue { setNeedsDisplay() } } }
    var returnIsEnabled = true { didSet { if returnIsEnabled != oldValue { setNeedsDisplay() } } }
    /// Drawn faintly on the space bar: the keyboard's language while it switches between two
    /// or more ("Français"), else the dictation language's name ("English", "Norsk"), with
    /// the language dictations paste in while they're translated ("Español → English").
    var spaceLabel: String? { didSet { if spaceLabel != oldValue { setNeedsDisplay() } } }
    /// The same as a code ("EN", "ES → EN"), which an iPhone's space bar shows small in its
    /// corner, as Apple's does.
    var spaceCode: String? { didSet { if spaceCode != oldValue { setNeedsDisplay() } } }
    /// A key just let go whose pop-up is still up: drawn held a moment longer, with it.
    var lingeringKind: KeyKind? { didSet { if lingeringKind != oldValue { invalidateChanges() } } }
    /// Called on every key going down, for clicks and haptics.
    var onKeyDown: ((KeyKind) -> Void)?
    /// Called when long-press accents open.
    var onAccentMenuOpened: (() -> Void)?
    /// A touch iOS moved off the Hex key, which is a view of its own (`TouchDownQueue`): down, and
    /// then up, with whether it was still on the key.
    var onHexKeyDown: (() -> Void)?
    var onHexKeyUp: ((_ onKey: Bool) -> Void)?
    private var hexKeyTouch: Int?
    /// The width of the screen the window is on; tests give their own.
    lazy var screenWidth: () -> CGFloat? = { [weak self] in self?.window?.keyboardScreen.bounds.width }
    let touchDowns = TouchDownQueue()

    private var touchIDs: [ObjectIdentifier: Int] = [:]
    private var nextTouchID = 0
    private var deleteTimer: Timer?
    private var deleteStartedAt: TimeInterval = 0
    /// Hold delete and slide left to delete word by word (`DeleteWordSwipe`).
    private(set) var deleteSwipe: DeleteWordSwipe?
    /// Each held key's pending hold: a letter's accents, or the space bar's trackpad.
    private var accentHoldWork: [Int: DispatchWorkItem] = [:]
    /// Function keys just tapped, still drawn shaded (`functionLinger`).
    private var lingeringFunctionKinds: Set<KeyKind> = []
    private var functionLingerWork: [KeyKind: DispatchWorkItem] = [:]
    /// Apple's delete, space, return, globe and emoji keys stay shaded about 60 ms after a tap
    /// lifts (iOS 27.2, 60 fps: 265–284 ms shown for 200 ms taps, Hex 200–210); a delete held
    /// long enough to repeat lets go at once.
    static let functionLinger: TimeInterval = 0.06
    /// The key labels' trackpad fade, out as the space bar becomes the trackpad and back in as it
    /// lets go: about 200 ms of visible change each way on Apple's, quick at first and starting a
    /// frame after the change (iOS 27.2, 60 fps); none with Reduce Motion.
    static let trackpadFade: TimeInterval = 0.24
    /// The keycaps' opacity while the space bar is the trackpad: Apple's go from white to
    /// (242, 242, 247) on its (226, 227, 232) light, and from 68 to 54 on 32 dark, about 60% of
    /// the way from the backdrop to the key (iOS 27.2).
    static let trackpadKeycapAlpha: CGFloat = 0.6
    private var glyphAlpha: CGFloat = 1
    private var glyphFade: (from: CGFloat, to: CGFloat, start: CFTimeInterval)?
    private var glyphFadeLink: CADisplayLink?
    private var lastDrawnLayoutRevision = -1
    private var lastDrawnLayer: KeyboardLayer?
    private var lastDrawnUppercase = false
    private var lastDrawnShift = ShiftStateMachine()
    private var lastDrawnPressed: Set<KeyKind> = []
    private var lastDrawnHideGlyphs = false
    /// Settings › Keyboard › Swipe typing, while it's on for the layout's language; its trail draws
    /// above the keys.
    var swipe: SwipeTyping? {
        didSet {
            guard swipe !== oldValue else { return }
            oldValue?.cancelAll()
            oldValue?.trail.removeFromSuperview()
            guard let swipe else { return }
            swipe.trail.frame = bounds
            swipe.trail.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            swipe.trail.palette = palette
            addSubview(swipe.trail)
        }
    }

    /// Rows something else has the place of: the bottom one while you dictate there, row 1
    /// under a notice where there's no bar. Their keys aren't drawn and take no touches.
    private(set) var coveredRows: Set<Int> = []

    func cover(rows: Set<Int>, animated: Bool) {
        guard rows != coveredRows else { return }
        coveredRows = rows
        setNeedsDisplay()
        guard animated, window != nil else { return }
        UIView.transition(
            with: self, duration: StripMotion.reducedFade,
            options: [.transitionCrossDissolve, .allowUserInteraction, .beginFromCurrentState],
            animations: { self.layer.displayIfNeeded() }
        )
    }

    init(engine: FullKeyboardEngine) {
        self.engine = engine
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        contentMode = .redraw
        isAccessibilityElement = false
        touchDowns.deliver = { [weak self] in self?.deliver($0) }
        touchDowns.drop = { [weak self] down, cancel in
            guard let self else { return }
            self.typingLog?.touch(.began, id: down.id, sample: down.sample, key: nil, under: nil)
            self.typingLog?.touch(.cancelled, id: cancel.id, sample: cancel.sample, key: nil, under: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The key area, and while you type the strip's lower half (`takesStripTouch(at:)`):
    /// this view lies over the strip, so it gets those touches before the suggestions.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if !coveredRows.isEmpty, let key = engine.layout.hitTest(point), coveredRows.contains(key.row) { return false }
        return engine.layout.touchAreaFrame.contains(point) || engine.takesStripTouch(at: point)
            || (engine.startsTwoThumbSelection && engine.layout.stripFrame.contains(point))
    }

    /// iOS 27 keeps a tap recognizer of its own on the keyboard's window, and it wins taps near the
    /// top of this view: the key goes down, then iOS cancels its touch at the lift and nothing types
    /// (Record typing logs on an iPhone). It wins even with `cancelsTouchesInView` off or told to
    /// wait for another recognizer to fail, but a recognizer that is disabled while a touch is hit-tested
    /// never gets that touch. So a touch the keys take turns the window's taps off until the main queue's
    /// next turn, after UIKit has handed the touch out and in time for the next one. Its pans and edge
    /// swipes stay on, and a tap that was already off isn't turned on.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard hit === self else { return hit }
        let taps = (window?.gestureRecognizers ?? []).filter { $0 is UITapGestureRecognizer && $0.isEnabled }
        guard !taps.isEmpty else { return hit }
        taps.forEach { $0.isEnabled = false }
        DispatchQueue.main.async { taps.forEach { $0.isEnabled = true } }
        return hit
    }

    // MARK: - Drawing

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let layout = engine.layout
        // nil on an iPad, whose keys are as large turned as upright and keep `LabelStyle`'s statics.
        let look = KeyboardKeyLook.of(layout)
        let radius = layout.metrics.cornerRadius
        var pressed = engine.pressedKinds
        if let lingeringKind { pressed.insert(lingeringKind) }
        pressed.formUnion(lingeringFunctionKinds)
        // Like Apple's spacebar trackpad, key glyphs fade out while sliding the cursor, and the
        // keycaps fade most of the way to blank (`trackpadKeycapAlpha`).
        let hideGlyphs = engine.isTrackpadActive || (engine.isSelectionActive && !engine.selectionActionsShown)
        lastDrawnLayoutRevision = engine.layoutRevision
        lastDrawnLayer = layout.layer
        lastDrawnUppercase = engine.keycapsUppercase
        lastDrawnShift = engine.shift
        lastDrawnPressed = pressed
        lastDrawnHideGlyphs = hideGlyphs
        let glyphAlpha = currentGlyphAlpha()
        let keycapAlpha = 1 - (1 - Self.trackpadKeycapAlpha) * (1 - glyphAlpha)
        let showGlyphs = { () -> Bool in
            context.setAlpha(glyphAlpha)
            return glyphAlpha > 0
        }

        for key in layout.keys {
            guard key.frame.intersects(rect), !coveredRows.contains(key.row) else { continue }
            context.setAlpha(keycapAlpha)
            // Keycaps on whole device pixels, as Apple draws them: crisp edges, not half-covered ones.
            let frame = pixelAligned(key.frame)
            // Row 4's labels sit where they would on Apple's taller row 4 (`bottomRowTrim`).
            let labelFrame = key.row == 3
                ? CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height + layout.metrics.bottomRowTrim)
                : frame
            if layout.isNumberPad, key.kind != .hex, key.kind != .globe {
                drawNumberPadKey(key, in: frame, pressed: pressed.contains(key.kind), landscape: layout.orientation == .landscape, look: KeyboardNumberPadLook.of(layout), context: context, radius: radius, showGlyphs: showGlyphs)
                continue
            }
            switch key.kind {
            case .hex:
                continue
            case .character:
                // The pressed key stays in place, grey, under iOS 27's floating pop-up.
                let fill = pressed.contains(key.kind) ? palette.keyHeldFill : palette.keyFill
                context.fillKeycap(frame, fill: fill, shadow: palette.keyShadow, radius: radius)
                guard showGlyphs() else { continue }
                if let upper = key.shifted, let lower = key.character, layout.metrics.pad?.isDocked == true {
                    // The docked iPad's two-symbol keys: the shifted one over the one typed, as Apple's.
                    // Pulled, the upper one slides to the middle at a symbol's size as the lower fades.
                    let p = flickPull(of: key)
                    let half = labelFrame.height / 2
                    let upperY = labelFrame.minY + (0.2 + 0.3 * p) * half
                    drawText(upper, in: CGRect(x: labelFrame.minX, y: upperY, width: labelFrame.width, height: half), font: .systemFont(ofSize: 18 + 3 * p, weight: .regular), color: palette.keyText)
                    if p < 1 {
                        let lowerY = labelFrame.midY - (0.2 - 0.3 * p) * half
                        drawText(lower, in: CGRect(x: labelFrame.minX, y: lowerY, width: labelFrame.width, height: half), font: .systemFont(ofSize: 18, weight: .regular), color: palette.keyText.withAlphaComponent(max(0, 1 - 2 * p)))
                    }
                    continue
                }
                if let flick = key.flick, layout.flicksHere {
                    drawFlickKey(key, flick: flick, in: labelFrame, look: look)
                    continue
                }
                drawCharacterLabel(key, in: labelFrame, look: look)
            case .space:
                // Apple's space bar unshades as it becomes the trackpad.
                let held = look == nil ? palette.spaceHeldFill : palette.functionHeldFill
                let fill = pressed.contains(.space) && !hideGlyphs ? held : palette.keyFill
                context.fillKeycap(frame, fill: fill, shadow: palette.keyShadow, radius: radius)
                guard showGlyphs() else { continue }
                if look != nil {
                    if let spaceCode { drawSpaceCode(spaceCode, in: frame) }
                } else if let spaceLabel {
                    drawText(spaceLabel, in: labelFrame, font: .systemFont(ofSize: 14.5, weight: .regular), color: palette.keyTextMuted)
                }
            case .returnKey:
                let isPressed = pressed.contains(.returnKey) && returnIsEnabled
                let isAction = returnStyle.isAction && !hideGlyphs
                let activeAction = isAction && returnIsEnabled
                let fill: UIColor = if activeAction {
                    isPressed ? palette.actionPressedFill : palette.actionFill
                } else if isAction {
                    palette.actionDisabledFill
                } else {
                    isPressed ? palette.functionHeldFill : palette.keyFill
                }
                let ink: UIColor = if !returnIsEnabled {
                    palette.returnDisabledInk
                } else if activeAction {
                    .white
                } else {
                    palette.keyText
                }
                context.fillKeycap(frame, fill: fill, shadow: palette.keyShadow, radius: radius)
                guard showGlyphs() else { continue }
                drawSymbol(
                    returnStyle.symbol,
                    in: labelFrame,
                    color: ink,
                    pointSize: look?.icon ?? 19,
                    weight: activeAction ? .medium : .regular,
                    yOffset: look?.bottomIconDrop ?? -0.33
                )
            case .shift:
                let shift = engine.shift
                let isPressed = pressed.contains(.shift)
                context.fillKeycap(frame, fill: isPressed ? palette.functionHeldFill : palette.keyFill, shadow: palette.keyShadow, radius: radius)
                guard showGlyphs() else { continue }
                let symbol = switch shift.state {
                case .off: shift.isHeld ? "shift.fill" : "shift"
                case .on: "shift.fill"
                case .locked: "capslock.fill"
                }
                drawSymbol(symbol, in: labelFrame, color: palette.keyText, pointSize: look?.icon ?? 19, yOffset: look?.shiftDrop ?? 0.67)
            case .delete:
                let lit = pressed.contains(.delete)
                context.fillKeycap(frame, fill: lit ? palette.functionHeldFill : palette.keyFill, shadow: palette.keyShadow, radius: radius)
                guard showGlyphs() else { continue }
                drawSymbol(lit ? "delete.left.fill" : "delete.left", in: labelFrame, color: palette.keyText, pointSize: look?.icon ?? 19, yOffset: look?.deleteDrop ?? 0.33)
            case .layerSwitch:
                let lit = pressed.contains(key.kind)
                context.fillKeycap(frame, fill: lit ? palette.keyHeldFill : palette.keyFill, shadow: palette.keyShadow, radius: radius)
                guard showGlyphs() else { continue }
                let style: LabelStyle = if let look {
                    key.row == 3 ? (key.kind == .layerSwitch(.letters) ? look.lettersKey : look.numbersKey) : key.label == "#+=" ? look.symbolsKey : look.backKey
                } else {
                    key.row == 3 ? .pageKey : key.label == "#+=" ? .symbolsPageKey : LabelStyle(size: 15.5, yOffset: 0)
                }
                drawText(key.label, in: labelFrame, font: style.font, color: palette.keyText, yOffset: style.yOffset, kern: style.kern)
            case .globe:
                let lit = pressed.contains(.globe)
                context.fillKeycap(frame, fill: lit ? palette.functionHeldFill : palette.keyFill, shadow: palette.keyShadow, radius: radius)
                guard showGlyphs() else { continue }
                drawSymbol("globe", in: labelFrame, color: palette.keyText, pointSize: look?.icon ?? 19, yOffset: look?.bottomIconDrop ?? -1)
            case .emoji:
                let lit = pressed.contains(.emoji)
                let fill = lit ? palette.functionHeldFill : palette.keyFill
                context.fillKeycap(frame, fill: fill, shadow: palette.keyShadow, radius: radius)
                guard showGlyphs() else { continue }
                drawEmojiFace(in: labelFrame, diameter: look?.icon ?? 19, yOffset: look?.bottomIconDrop ?? -0.67, context: context, keyFill: fill)
            case .dismiss:
                let lit = pressed.contains(.dismiss)
                context.fillKeycap(frame, fill: lit ? palette.functionHeldFill : palette.keyFill, shadow: palette.keyShadow, radius: radius)
                guard showGlyphs() else { continue }
                drawSymbol("keyboard.chevron.compact.down", in: labelFrame, color: palette.keyText, pointSize: 19, yOffset: 0)
            }
        }
    }

    /// A key of Hex's number pad (`KeyboardNumberPad`), as Apple's draws it (iOS 27.2 and 26.5):
    /// a digit in 22 pt type, its centre 19 pt below a 48 pt keycap's top, and upright the
    /// letters under it in 10 pt semibold capitals spaced apart, centred 38.5 pt down; turned,
    /// the digit centred and the letters right of it. Delete and the decimal separator stand
    /// on the backdrop without a keycap; a press greys the keycap and raises no pop-up. `look` has
    /// the sizes where Apple draws them differently; a digit held there takes the darker grey of
    /// Apple's shift and delete (197, 198, 203; 128 in dark, iOS 27.3).
    private func drawNumberPadKey(
        _ key: KeyboardKey,
        in frame: CGRect,
        pressed: Bool,
        landscape: Bool,
        look: KeyboardNumberPadLook?,
        context: CGContext,
        radius: CGFloat,
        showGlyphs: () -> Bool
    ) {
        let digit = key.character.map { KeyboardNumberPad.letters(for: $0) != nil || $0.first?.isNumber == true } ?? false
        // The digits are keys and take a theme; delete and the separator stand on iOS's glass,
        // so they keep the system's grey and ink even pressed.
        if digit {
            let held = look == nil ? palette.keyHeldFill : palette.functionHeldFill
            context.fillKeycap(frame, fill: pressed ? held : palette.keyFill, shadow: palette.keyShadow, radius: radius)
        } else if pressed {
            context.fillKeycap(frame, fill: look == nil ? palette.systemHeldFill : palette.systemPadHeldFill, shadow: .clear, radius: radius)
        }
        let ink = digit ? palette.keyText : palette.textBase
        guard showGlyphs() else { return }
        if key.kind == .delete {
            drawSymbol(pressed ? "delete.left.fill" : "delete.left", in: frame, color: ink, pointSize: look?.icon ?? 20)
            return
        }
        guard let text = key.character else { return }
        if let look {
            let style = digit ? look.digit(row: key.row) : look.separator
            drawText(text, in: frame, font: style.font, color: ink, yOffset: style.yOffset)
            if let letters = KeyboardNumberPad.letters(for: text) {
                let style = look.letters(row: key.row)
                drawText(letters, in: frame, font: style.font, color: ink, yOffset: style.yOffset, kern: style.kern)
            }
            return
        }
        let digitFont = UIFont.systemFont(ofSize: 22, weight: .regular)
        let scale = frame.height / 48
        let letters = KeyboardNumberPad.letters(for: text)
        let lettersAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 10, weight: .semibold), .kern: 2.0, .foregroundColor: ink,
        ]
        if landscape {
            let digitSize = (text as NSString).size(withAttributes: [.font: digitFont])
            drawText(text, in: frame, font: digitFont, color: ink)
            if let letters {
                let size = (letters as NSString).size(withAttributes: lettersAttributes)
                (letters as NSString).draw(
                    at: CGPoint(x: frame.midX + digitSize.width / 2 + 8, y: frame.midY - size.height / 2),
                    withAttributes: lettersAttributes
                )
            }
            return
        }
        let digitFrame = CGRect(x: frame.minX, y: frame.minY + 19 * scale - frame.height / 2, width: frame.width, height: frame.height)
        drawText(text, in: digitFrame, font: digitFont, color: ink)
        guard let letters else { return }
        let size = (letters as NSString).size(withAttributes: lettersAttributes)
        // Kern adds space after the last letter too: centre the ink, not the advance.
        (letters as NSString).draw(
            at: CGPoint(x: frame.midX - (size.width - 2) / 2, y: frame.minY + 38.5 * scale - size.height / 2),
            withAttributes: lettersAttributes
        )
    }

    /// `rect` with its edges on this screen's pixel grid.
    private func pixelAligned(_ rect: CGRect) -> CGRect {
        let scale = max(1, traitCollection.displayScale)
        let x0 = (rect.minX * scale).rounded() / scale
        let x1 = (rect.maxX * scale).rounded() / scale
        let y0 = (rect.minY * scale).rounded() / scale
        let y1 = (rect.maxY * scale).rounded() / scale
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// A character key's label, as the key draws it without a flick: the letter's own style, or
    /// the symbol's.
    private func drawCharacterLabel(_ key: KeyboardKey, in frame: CGRect, look: KeyboardKeyLook?, color: UIColor? = nil) {
        let layout = engine.layout
        var label = Self.keycapLabel(engine.keycapLabel(for: key))
        let isLetter = label.first?.isLetter == true
        let isUpperLetter = layout.layer == .letters && engine.keycapsUppercase && label.first?.isUppercase == true
        let style: LabelStyle = if let look {
            isLetter ? look.letter(capital: isUpperLetter, row: key.row) : look.symbol(label, row: key.row)
        } else if isUpperLetter {
            .capital
        } else {
            isLetter ? .lowercase : LabelStyle.symbolOverrides[label] ?? .symbol
        }
        if let shown = style.shows { label = shown }
        if layout.layer == .letters, isLetter {
            drawLetter(label, in: frame, style: style, capital: isUpperLetter, color: color)
        } else {
            drawText(label, in: frame.offsetBy(dx: style.xOffset, dy: 0), font: style.font, color: color ?? palette.keyText, yOffset: style.yOffset)
        }
    }

    /// The language's code small in the space bar's lower right corner, as Apple's "EN": 5 pt in
    /// from the side, its baseline 7.4 pt up, at 30% of the label colour (20% on white keys).
    private func drawSpaceCode(_ code: String, in frame: CGRect) {
        let font = LabelStyle.spaceCode.font
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: palette.spaceCodeText]
        let width = (code as NSString).size(withAttributes: attributes).width
        (code as NSString).draw(at: CGPoint(x: frame.maxX - 5 - width, y: frame.maxY - 7.4 - font.ascender), withAttributes: attributes)
    }

    /// How far a pull has brought `key`'s flick character, 0 to 1; with Reduce Motion it jumps
    /// half way.
    private func flickPull(of key: KeyboardKey) -> CGFloat {
        let pulled = engine.touches.values.first { $0.key.kind == key.kind && $0.flick != nil }?.flick ?? 0
        return UIAccessibility.isReduceMotionEnabled ? (pulled >= KeyboardFlicks.commitProgress ? 1 : 0) : pulled
    }

    /// A key with a flick (`KeyboardFlicks`). On a docked iPad, as Apple's draws it (iPad mini,
    /// iPadOS 27.2): the flick character about 12.5 pt high, grey, centred 14.5 pt below a 55.5 pt
    /// keycap's top, and the label 11 pt below the middle. Pulled, the character slides to the
    /// middle at the label's size, darkening as the label fades (both by half way); with Reduce Motion it
    /// takes the label's place at once, half way.
    ///
    /// On an iPhone (Settings › Labs › Numbers on row 1) there is no room for a label above the
    /// middle: the letter keeps its own size and place, the digit sits small above it, and a pull
    /// brings the digit down over the letter, which fades, to Apple's flick sizes for a 43 pt key.
    private func drawFlickKey(_ key: KeyboardKey, flick: String, in frame: CGRect, look: KeyboardKeyLook?) {
        let p = flickPull(of: key)
        let size: CGFloat
        let centre: CGFloat
        if engine.layout.metrics.pad?.isDocked == true {
            let scale = frame.height / 55.5
            if p < 1 {
                let labelText = Self.keycapLabel(engine.keycapLabel(for: key))
                let labelFont = UIFont.systemFont(ofSize: 21 * scale, weight: .regular)
                let labelFrame = frame.offsetBy(dx: 0, dy: (11 + 8 * p) * scale)
                drawText(labelText, in: labelFrame, font: labelFont, color: palette.keyText.withAlphaComponent(max(0, 1 - 2 * p)))
            }
            size = (13 + 8 * p) * scale
            centre = frame.minY + (14.5 + (frame.height / scale / 2 - 14.5) * p) * scale
        } else {
            // The phone: the letter keeps its own label, the digit sits 10.5 pt below the key's
            // top at 10.5 pt, and a pull brings it to the middle at 20 pt as the letter fades.
            if p < 1 {
                drawCharacterLabel(key, in: frame, look: look, color: palette.keyText.withAlphaComponent(max(0, 1 - 2 * p)))
            }
            size = 10.5 + 9.5 * p
            centre = frame.minY + 10.5 + (frame.midY - frame.minY - 10.5) * p
        }
        let flickFrame = CGRect(x: frame.minX, y: centre - frame.height / 2, width: frame.width, height: frame.height)
        let color = palette.keyText.withAlphaComponent(0.45 + 0.55 * min(1, 2 * p))
        drawText(flick, in: flickFrame, font: UIFont.systemFont(ofSize: size, weight: .regular), color: color)
    }

    private func drawText(_ text: String, in frame: CGRect, font: UIFont, color: UIColor, yOffset: CGFloat = 0, kern: CGFloat = 0) {
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if kern != 0 { attributes[.kern] = kern }
        let size = (text as NSString).size(withAttributes: attributes)
        // Kern adds space after the last letter too: centre the ink, not the advance.
        let origin = CGPoint(
            x: frame.midX - (size.width - kern) / 2,
            y: frame.midY - size.height / 2 + yOffset
        )
        (text as NSString).draw(at: origin, withAttributes: attributes)
    }

    /// Apple's portrait letters sit a little right of where centring by advance puts them, by
    /// the same amount on every iPhone of a scale (iOS 27.2 simulators, ink centroids of all 26
    /// letters at native resolution, light and dark): lowercase 0.13-0.22 pt on 3x screens (17
    /// Pro, 17e, Air, Pro Max), capitals within 0.13 either way, and 0.55 and 0.23 on the 2x SE.
    /// Each key's letter also strays up to about 0.6 pt from that, in a pattern that differs from
    /// one iPhone to the next, so it isn't modelled.
    private func drawLetter(_ text: String, in frame: CGRect, style: LabelStyle, capital: Bool, color: UIColor? = nil) {
        let attributes: [NSAttributedString.Key: Any] = [.font: style.font, .foregroundColor: color ?? palette.keyText]
        let size = (text as NSString).size(withAttributes: attributes)
        let nudge: CGFloat = traitCollection.displayScale >= 3 ? (capital ? 0 : 0.17) : (capital ? 0.23 : 0.55)
        (text as NSString).draw(
            at: CGPoint(x: frame.midX + nudge - size.width / 2, y: frame.midY - size.height / 2 + style.yOffset),
            withAttributes: attributes
        )
    }

    /// Apple's emoji key shows a grinning face that no public SF Symbol has (iOS 27.2: an open
    /// mouth with a band of teeth; Hex drew face.smiling, a closed smile, at 16 pt turned).
    /// Drawn to measurements of its 3x screenshots on every iPhone, in pt for a 19 pt face
    /// (18 turned, 20 on the Duo): a 1.58 ring (a solid face in dark, its
    /// features cut out); 2 x 2.67 eyes 2.78 either side and 2.13 above the centre; a mouth 12.33
    /// wide, its top 0.5 below the centre at the corners and 1.5 in the middle, its bottom an arc
    /// 6.5 down; teeth a 1 pt band 1 under its top, always the light colour.
    private struct EmojiFacePaths {
        let eyes = [CGRect(x: -3.78, y: -3.465, width: 2, height: 2.67), CGRect(x: 1.78, y: -3.465, width: 2, height: 2.67)]
        let mouth: CGPath
        let darkFace: CGPath
        let innerMouthClip: CGPath
        let teethBand: CGPath

        init() {
            let w: CGFloat = 6.17
            let kappa: CGFloat = 0.5523
            let m = CGMutablePath()
            m.move(to: CGPoint(x: -w, y: 0.5))
            m.addQuadCurve(to: CGPoint(x: w, y: 0.5), control: CGPoint(x: 0, y: 2.5))
            m.addCurve(to: CGPoint(x: 0, y: 6.5), control1: CGPoint(x: w, y: 0.5 + 6 * kappa), control2: CGPoint(x: w * kappa, y: 6.5))
            m.addCurve(to: CGPoint(x: -w, y: 0.5), control1: CGPoint(x: -w * kappa, y: 6.5), control2: CGPoint(x: -w, y: 0.5 + 6 * kappa))
            m.closeSubpath()
            mouth = m

            let f = CGMutablePath()
            f.addEllipse(in: CGRect(x: -9.5, y: -9.5, width: 19, height: 19))
            eyes.forEach { f.addEllipse(in: $0) }
            f.addPath(m)
            darkFace = f

            let clip = CGMutablePath()
            clip.addPath(m)
            clip.addPath(m.copy(strokingWithWidth: 1.8, lineCap: .butt, lineJoin: .round, miterLimit: 10))
            innerMouthClip = clip

            let b = CGMutablePath()
            b.move(to: CGPoint(x: -w, y: 1.5))
            b.addQuadCurve(to: CGPoint(x: w, y: 1.5), control: CGPoint(x: 0, y: 3.5))
            b.addLine(to: CGPoint(x: w, y: 2.5))
            b.addQuadCurve(to: CGPoint(x: -w, y: 2.5), control: CGPoint(x: 0, y: 4.5))
            b.closeSubpath()
            teethBand = b
        }
    }

    private static let emojiFace = EmojiFacePaths()

    private func drawEmojiFace(in frame: CGRect, diameter: CGFloat, yOffset: CGFloat, context: CGContext, keyFill: UIColor) {
        let ink = palette.keyText.cgColor
        let paths = Self.emojiFace
        context.saveGState()
        context.translateBy(x: frame.midX, y: frame.midY + yOffset)
        let k = diameter / 19
        context.scaleBy(x: k, y: k)
        if palette.keysAreDark {
            context.addPath(paths.darkFace)
            context.setFillColor(ink)
            context.fillPath(using: .evenOdd)
        } else {
            context.setStrokeColor(ink)
            context.setLineWidth(1.58)
            context.strokeEllipse(in: CGRect(x: -8.71, y: -8.71, width: 17.42, height: 17.42))
            context.setFillColor(ink)
            paths.eyes.forEach { context.fillEllipse(in: $0) }
            context.addPath(paths.mouth)
            context.fillPath()
        }
        context.addPath(paths.mouth)
        context.clip()
        context.addPath(paths.innerMouthClip)
        context.clip(using: .evenOdd)
        context.setFillColor(palette.keysAreDark ? ink : keyFill.cgColor)
        context.addPath(paths.teethBand)
        context.fillPath()
        context.restoreGState()
    }

    private struct SymbolKey: Hashable {
        let name: String
        let pointSize: CGFloat
        let weight: Int
        let rgba: UInt32
        let bold: Bool
    }

    private static var symbolCache: [SymbolKey: UIImage] = [:]

    private static func rgbaKey(_ color: UIColor) -> UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        let ri = UInt32((min(1, max(0, r)) * 255).rounded())
        let gi = UInt32((min(1, max(0, g)) * 255).rounded())
        let bi = UInt32((min(1, max(0, b)) * 255).rounded())
        let ai = UInt32((min(1, max(0, a)) * 255).rounded())
        return (ri << 24) | (gi << 16) | (bi << 8) | ai
    }

    static func purgeCaches() {
        symbolCache.removeAll()
    }

    private func drawSymbol(
        _ name: String,
        in frame: CGRect,
        color: UIColor,
        pointSize: CGFloat = 18,
        weight: UIImage.SymbolWeight = .regular,
        yOffset: CGFloat = 0
    ) {
        let key = SymbolKey(name: name, pointSize: pointSize, weight: weight.rawValue, rgba: Self.rgbaKey(color), bold: UIAccessibility.isBoldTextEnabled)
        let image: UIImage
        if let cached = Self.symbolCache[key] {
            image = cached
        } else {
            let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
            guard let rendered = UIImage(systemName: name, withConfiguration: config)?
                .withTintColor(color, renderingMode: .alwaysOriginal) else { return }
            if Self.symbolCache.count >= 64 { Self.symbolCache.removeAll(keepingCapacity: true) }
            Self.symbolCache[key] = rendered
            image = rendered
        }
        let size = image.size
        image.draw(in: CGRect(
            x: frame.midX - size.width / 2,
            y: frame.midY - size.height / 2 + yOffset,
            width: size.width,
            height: size.height
        ))
    }

    /// A key label's type. `yOffset` and `xOffset` move it from the key's centre. The statics are an iPad's,
    /// fitted to Apple's labels by ink box and darkness (iOS 27.2); an iPhone's are
    /// `KeyboardKeyLook`'s.
    struct LabelStyle: Equatable {
        var size: CGFloat
        var weight: UIFont.Weight = .regular
        var yOffset: CGFloat
        var xOffset: CGFloat = 0
        /// The system font's own axes, where the label needs more than a size and a weight.
        var axes: Axes?
        /// Space between the letters of a label that has several.
        var kern: CGFloat = 0
        /// The font's case-sensitive forms, as Apple's symbol labels use: brackets, dashes and
        /// the like sit centred on the digits instead of on lowercase letters.
        var caseSensitive = false
        /// A different glyph to draw (the key still types its own character).
        var shows: String?

        @MainActor var font: UIFont {
            let bold = UIAccessibility.isBoldTextEnabled
            let key = FontKey(size: size, weight: weight.rawValue, axes: axes, caseSensitive: caseSensitive, bold: bold)
            if let font = Self.fonts[key] { return font }
            var font = axes?.font(size: size, bold: bold) ?? UIFont.systemFont(ofSize: size, weight: weight)
            if caseSensitive {
                let settings: [[UIFontDescriptor.FeatureKey: Int]] = [[.type: kCaseSensitiveLayoutType, .selector: kCaseSensitiveLayoutOnSelector]]
                font = UIFont(descriptor: font.fontDescriptor.addingAttributes([.featureSettings: settings]), size: size)
            }
            Self.fonts[key] = font
            return font
        }

        private struct FontKey: Hashable {
            let size: CGFloat
            let weight: CGFloat
            let axes: Axes?
            let caseSensitive: Bool
            /// iOS makes even a plain system font heavier while Bold Text is on.
            let bold: Bool
        }

        @MainActor private static var fonts: [FontKey: UIFont] = [:]

        /// Lowercase letters: 24.5 pt (Hex drew 22.5), 2.3 pt above the centre.
        static let lowercase = LabelStyle(size: 24.5, yOffset: -2.33)
        /// Capitals: 21 pt a little heavier than regular, 1.33 pt up. At 1 pt they sat 0.27 pt
        /// below Apple's (ink centroids, every letter, light and dark, 17 Pro and Pro Max); text
        /// lands on whole pixels, so the fix is a whole pixel.
        static let capital = LabelStyle(size: 21, weight: UIFont.Weight(rawValue: 0.12), yOffset: -1.33)
        /// Digits, punctuation and symbols: 21.5 pt, a touch heavier, case-sensitive forms.
        static let symbol = LabelStyle(size: 21.5, weight: UIFont.Weight(rawValue: 0.08), yOffset: -1.33, caseSensitive: true)
        /// The symbols Apple draws at their own sizes, fitted one by one (`<` and `>` fit
        /// no size: Apple's are a different shape).
        static let symbolOverrides: [String: LabelStyle] = [
            "/": LabelStyle(size: 20.25, weight: UIFont.Weight(rawValue: 0.08), yOffset: -1, caseSensitive: true),
            "\\": LabelStyle(size: 20.25, weight: UIFont.Weight(rawValue: 0.08), yOffset: -1, caseSensitive: true),
            "|": LabelStyle(size: 20.25, weight: UIFont.Weight(rawValue: 0.08), yOffset: -1.33, caseSensitive: true),
            ":": LabelStyle(size: 25.5, weight: UIFont.Weight(rawValue: 0.08), yOffset: -1.66),
            ".": LabelStyle(size: 22.25, weight: UIFont.Weight(rawValue: 0.23), yOffset: 1.66, caseSensitive: true),
            ",": LabelStyle(size: 26.75, weight: UIFont.Weight(rawValue: -0.05), yOffset: -0.34, caseSensitive: true),
            "#": LabelStyle(size: 25.5, weight: UIFont.Weight(rawValue: -0.05), yOffset: -1.67),
            "*": LabelStyle(size: 20, weight: UIFont.Weight(rawValue: 0.04), yOffset: -1.33, caseSensitive: true),
            "=": LabelStyle(size: 20, weight: UIFont.Weight(rawValue: -0.05), yOffset: -2.67),
            "~": LabelStyle(size: 22.25, weight: UIFont.Weight(rawValue: 0.23), yOffset: -3, caseSensitive: true),
            "_": LabelStyle(size: 20.5, weight: UIFont.Weight(rawValue: 0.08), yOffset: 2.33, caseSensitive: true),
            // Apple's bullet is a large dot, the shape of U+2981.
            "\u{2022}": LabelStyle(size: 25.25, weight: UIFont.Weight(rawValue: 0.12), yOffset: -3, caseSensitive: true, shows: "\u{2981}"),
        ]
        /// 123 and ABC on row 4: 17.75 pt (Hex drew 15.5).
        static let pageKey = LabelStyle(size: 17.75, weight: UIFont.Weight(rawValue: 0.06), yOffset: -1)
        /// #+= on row 3: small, 12.25 pt and heavier.
        static let symbolsPageKey = LabelStyle(size: 12.25, weight: UIFont.Weight(rawValue: 0.2), yOffset: -0.33)
    }

    /// What a character key shows: Apple's numbers page labels its quote keys with curly marks
    /// (” and ’); the keys still type straight ones.
    static func keycapLabel(_ label: String) -> String {
        switch label {
        case "\"": "\u{201D}"
        case "'": "\u{2019}"
        default: label
        }
    }

    // MARK: - Touches

    private func id(for touch: UITouch, creating: Bool) -> Int? {
        let key = ObjectIdentifier(touch)
        if let id = touchIDs[key] { return id }
        guard creating else { return nil }
        nextTouchID += 1
        touchIDs[key] = nextTouchID
        return nextTouchID
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            guard let id = id(for: touch, creating: true) else { continue }
            receive(.began, id: id, sample: TypingLogTouchSample(touch, in: self))
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let id = id(for: touch, creating: false) else { continue }
            receive(.moved, id: id, sample: TypingLogTouchSample(touch, in: self), coalesced: coalesced(touch, event))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            guard let id = touchIDs.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            receive(.ended, id: id, sample: TypingLogTouchSample(touch, in: self), coalesced: coalesced(touch, event))
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let id = touchIDs.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            receive(.cancelled, id: id, sample: TypingLogTouchSample(touch, in: self))
        }
    }

    /// Where a swipe's finger was between two samples.
    private func coalesced(_ touch: UITouch, _ event: UIEvent?) -> [TypingLogTouchSample] {
        guard swipe != nil, let all = event?.coalescedTouches(for: touch), all.count > 1 else { return [] }
        return all.dropLast().map { TypingLogTouchSample($0, in: self) }
    }

    /// A sample as iOS gives it. A touch-down iOS may have moved waits for the real one.
    func receive(_ phase: TypingLogTouchPhase, id: Int, sample: TypingLogTouchSample, coalesced: [TypingLogTouchSample] = []) {
        touchDowns.add(
            TouchDownQueue.Touch(phase: phase, id: id, sample: sample, coalesced: coalesced),
            mayBeMoved: mayBeMoved(sample.point)
        )
    }

    /// Whether iOS may have moved a touch-down to `point` from farther right (`TouchDownQueue`).
    func mayBeMoved(_ point: CGPoint) -> Bool {
        TouchDownQueue.mayBeMoved(x: point.x, keyboardWidth: bounds.width, screenWidth: screenWidth())
    }

    private func deliver(_ touch: TouchDownQueue.Touch) {
        let id = touch.id, sample = touch.sample
        if touch.phase == .began, sample.movedFrom != nil, engine.layout.hitTest(sample.point)?.kind == .hex {
            typingLog?.touch(.began, id: id, sample: sample, key: engine.layout.key(.hex), under: engine.layout.key(.hex))
            hexKeyTouch = id
            onHexKeyDown?()
            return
        }
        if hexKeyTouch == id {
            guard touch.phase == .ended || touch.phase == .cancelled else { return }
            let hex = engine.layout.key(.hex)
            typingLog?.touch(touch.phase, id: id, sample: sample, key: hex, under: engine.layout.hitTest(sample.point))
            hexKeyTouch = nil
            onHexKeyUp?(touch.phase == .ended && engine.layout.hitTest(sample.point)?.kind == .hex)
            return
        }
        if let swipe, touch.phase == .moved || touch.phase == .ended && swipe.owns(id) {
            for point in touch.coalesced { swipe.recordCoalesced(id: id, point: point.point, time: point.timestamp) }
        }
        switch touch.phase {
        case .began: began(id: id, sample: sample)
        case .moved: moved(id: id, sample: sample)
        case .ended: ended(id: id, sample: sample)
        case .cancelled: cancelled(id: id, sample: sample)
        }
    }

    // One finger's samples, from UIKit or a test. Record typing logs writes the touch line
    // before the engine acts on a press or a release, so the edits it causes follow it,
    // and after a move, so the line names the key the finger slid onto.

    func began(id: Int, sample: TypingLogTouchSample) {
        // A second finger on the trackpad: Two-thumb selection takes it, or it's ignored as
        // before (no click, no key). While its actions show, a touch only dismisses them.
        if engine.selectionActionsShown {
            engine.touchBegan(id: id, at: sample.point)
            return
        }
        if engine.isSelectionActive { return }
        if engine.isTrackpadActive {
            guard engine.startsTwoThumbSelection else { return }
            typingLog?.touch(.began, id: id, sample: sample, key: engine.key(at: sample.point), under: engine.layout.hitTest(sample.point))
            engine.touchBegan(id: id, at: sample.point)
            return
        }
        // A swipe still under way types its word before this key's letter.
        swipe?.touchWillBegin()
        // The key's tick and click go first, on touch-down as Apple's do: the press's own work
        // (a rollover's commit, autocorrect, suggestions) used to run before them and could
        // delay them by tens of milliseconds while typing fast.
        if let kind = engine.keyKind(at: sample.point) {
            onKeyDown?(kind)
        }
        if let log = typingLog {
            log.touch(.began, id: id, sample: sample, key: engine.key(at: sample.point), under: engine.layout.hitTest(sample.point))
        }
        engine.touchBegan(id: id, at: sample.point)
        if var active = engine.touches[id] {
            active.downTime = sample.timestamp
            engine.touches[id] = active
            let kind = active.key.kind
            if kind == .delete {
                startDeleteRepeat()
                deleteSwipe?.finish()
                deleteSwipe = DeleteWordSwipe(engine: engine, touchID: id, startX: sample.point.x)
            }
            if case .character = kind { armAccentTimer(for: id) }
            if kind == .space { armTrackpadHold(for: id) }
        }
        swipe?.began(id: id, at: sample.point, time: sample.timestamp)
    }

    func moved(id: Int, sample: TypingLogTouchSample) {
        // Check row-2-to-space downward retargeting BEFORE swipe promotion so a low row-2
        // thumb slide onto Space never flashes the swipe trail.
        if swipe?.owns(id) != true,
           let touch = engine.touches[id],
           let space = engine.rowTwoSlideToSpace(touch, at: sample.point) {
            swipe?.forget(id)
            cancelAccentTimer(for: id)
            engine.touches[id] = space
            engine.onChange?()
            armTrackpadHold(for: id)
            typingLog?.touch(.moved, id: id, sample: sample, key: space.key, under: engine.layout.hitTest(sample.point))
            return
        }
        // A letter touch that went past the swipe threshold moves the trail, not the keys.
        if let swipe, swipe.moved(id: id, to: sample.point, time: sample.timestamp) {
            cancelAccentTimer(for: id)
            typingLog?.touch(.moved, id: id, sample: sample, key: nil, under: engine.layout.hitTest(sample.point))
            return
        }
        let previousKey = engine.touches[id]?.key.kind
        engine.touchMoved(id: id, to: sample.point, time: sample.timestamp)
        let current = engine.touches[id]?.key
        typingLog?.touch(.moved, id: id, sample: sample, key: current, under: engine.layout.hitTest(sample.point))
        // A pulled key flicks: its hold opens no accents.
        if engine.touches[id]?.flick != nil { cancelAccentTimer(for: id) }
        if current?.kind != previousKey {
            cancelAccentTimer(for: id)
            if case .character = current?.kind {
                armAccentTimer(for: id)
            }
        }
        if let swipe = deleteSwipe, swipe.touchID == id, swipe.move(to: sample.point.x) {
            stopDeleteRepeat()
        }
    }

    func ended(id: Int, sample: TypingLogTouchSample) {
        cancelAccentTimer(for: id)
        if let swipe, swipe.owns(id) {
            typingLog?.touch(.ended, id: id, sample: sample, key: nil, under: engine.layout.hitTest(sample.point))
            swipe.ended(id: id, at: sample.point, time: sample.timestamp)
            return
        }
        swipe?.forget(id)
        let lingering = lingerKind(forEnding: id)
        if engine.touches[id]?.key.kind == .delete { stopDeleteRepeat() }
        finishDeleteSwipe(for: id)
        typingLog?.touch(.ended, id: id, sample: sample, key: engine.touches[id]?.key, under: engine.layout.hitTest(sample.point))
        engine.touchEnded(id: id, at: sample.point)
        if let lingering { linger(lingering) }
    }

    /// The function key a lifting touch leaves shaded a moment, if any.
    private func lingerKind(forEnding id: Int) -> KeyKind? {
        guard let touch = engine.touches[id], !touch.isTrackpad else { return nil }
        switch touch.key.kind {
        case .delete:
            let repeated = CACurrentMediaTime() - deleteStartedAt >= FullKeyboardEngine.repeatDelay
            return repeated || deleteSwipe?.touchID == id && deleteSwipe?.isActive == true ? nil : .delete
        case .space, .returnKey, .globe, .emoji, .dismiss:
            return touch.key.kind
        default:
            return nil
        }
    }

    /// Invalidates only the keys whose visual state changed when layout, layer, casing, shift
    /// and trackpad state are unchanged, avoiding 35-key full-plane CoreGraphics redraws on taps.
    func invalidateChanges() {
        let layout = engine.layout
        let hideGlyphs = engine.isTrackpadActive || (engine.isSelectionActive && !engine.selectionActionsShown)
        let hasActiveFlick = engine.touches.values.contains { $0.flick != nil }
        guard lastDrawnLayoutRevision == engine.layoutRevision,
              lastDrawnLayer == layout.layer,
              lastDrawnUppercase == engine.keycapsUppercase,
              lastDrawnShift == engine.shift,
              lastDrawnHideGlyphs == hideGlyphs,
              glyphFade == nil,
              !hasActiveFlick else {
            setNeedsDisplay()
            return
        }
        var pressed = engine.pressedKinds
        if let lingeringKind { pressed.insert(lingeringKind) }
        pressed.formUnion(lingeringFunctionKinds)
        let diff = pressed.symmetricDifference(lastDrawnPressed)
        guard !diff.isEmpty else { return }
        for key in layout.keys where diff.contains(key.kind) {
            setNeedsDisplay(key.frame.insetBy(dx: -3, dy: -3))
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            endGlyphFade(at: engine.isTrackpadActive ? 0 : 1)
        }
    }

    private func linger(_ kind: KeyKind) {
        functionLingerWork.removeValue(forKey: kind)?.cancel()
        lingeringFunctionKinds.insert(kind)
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.functionLingerWork.removeValue(forKey: kind)
                if self.lingeringFunctionKinds.remove(kind) != nil { self.invalidateChanges() }
            }
        }
        functionLingerWork[kind] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.functionLinger, execute: work)
        invalidateChanges()
    }

    private func endFunctionLingers() {
        functionLingerWork.values.forEach { $0.cancel() }
        functionLingerWork.removeAll()
        if !lingeringFunctionKinds.isEmpty {
            lingeringFunctionKinds.removeAll()
            invalidateChanges()
        }
    }

    /// The labels' opacity for this frame, easing toward hidden while the trackpad is on.
    private func currentGlyphAlpha() -> CGFloat {
        let target: CGFloat = engine.isTrackpadActive || (engine.isSelectionActive && !engine.selectionActionsShown) ? 0 : 1
        if glyphFade?.to != target, glyphFade != nil || glyphAlpha != target {
            if window == nil || UIAccessibility.isReduceMotionEnabled {
                endGlyphFade(at: target)
            } else {
                glyphFade = (glyphAlpha, target, CACurrentMediaTime())
                if glyphFadeLink == nil {
                    let link = CADisplayLink(target: GlyphFadeTicker(self), selector: #selector(GlyphFadeTicker.tick))
                    link.add(to: .main, forMode: .common)
                    glyphFadeLink = link
                }
            }
        }
        if let fade = glyphFade {
            let t = min(1, max(0, (CACurrentMediaTime() - fade.start) / Self.trackpadFade))
            let eased = t * (2 - t)
            glyphAlpha = fade.from + (fade.to - fade.from) * eased
        }
        return glyphAlpha
    }

    fileprivate func glyphFadeTick() {
        guard let fade = glyphFade else { return endGlyphFade(at: glyphAlpha) }
        if CACurrentMediaTime() - fade.start >= Self.trackpadFade { endGlyphFade(at: fade.to) }
        setNeedsDisplay()
    }

    private func endGlyphFade(at alpha: CGFloat) {
        glyphFade = nil
        glyphAlpha = alpha
        glyphFadeLink?.invalidate()
        glyphFadeLink = nil
    }

    func cancelled(id: Int, sample: TypingLogTouchSample) {
        cancelAccentTimer(for: id)
        if let swipe, swipe.owns(id) {
            typingLog?.touch(.cancelled, id: id, sample: sample, key: nil, under: engine.layout.hitTest(sample.point))
            swipe.cancelled(id: id)
            return
        }
        swipe?.forget(id)
        if engine.touches[id]?.key.kind == .delete { stopDeleteRepeat() }
        finishDeleteSwipe(for: id)
        typingLog?.touch(.cancelled, id: id, sample: sample, key: engine.touches[id]?.key, under: engine.layout.hitTest(sample.point))
        engine.touchCancelled(id: id)
    }

    private var typingLog: TypingLogger? { engine.typingLog }

    func cancelAllTouches() {
        if !touchIDs.isEmpty {
            typingLog?.ui("touches_cancelled", [TypingLogField("count", .int(touchIDs.count))])
        }
        touchIDs.removeAll()
        touchDowns.removeAll()
        if hexKeyTouch != nil {
            hexKeyTouch = nil
            onHexKeyUp?(false)
        }
        for work in accentHoldWork.values { work.cancel() }
        accentHoldWork.removeAll()
        stopDeleteRepeat()
        deleteSwipe?.finish()
        deleteSwipe = nil
        swipe?.cancelAll()
        endFunctionLingers()
        engine.cancelAllTouches()
    }

    private func finishDeleteSwipe(for id: Int) {
        guard let swipe = deleteSwipe, swipe.touchID == id else { return }
        swipe.finish()
        deleteSwipe = nil
    }

    private func armAccentTimer(for id: Int) {
        cancelAccentTimer(for: id)
        // Apple's number pad holds nothing.
        guard !engine.layout.isNumberPad else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.accentHoldWork.removeValue(forKey: id)
                if self.engine.openAccentMenuIfEligible(forTouch: id) {
                    self.onAccentMenuOpened?()
                }
            }
        }
        accentHoldWork[id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + FullKeyboardEngine.accentHoldDelay, execute: work)
    }

    private func armTrackpadHold(for id: Int) {
        cancelAccentTimer(for: id)
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.accentHoldWork.removeValue(forKey: id)
                self.engine.holdSpace(forTouch: id)
            }
        }
        accentHoldWork[id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + FullKeyboardEngine.trackpadHoldDelay, execute: work)
    }

    private func cancelAccentTimer(for id: Int) {
        accentHoldWork.removeValue(forKey: id)?.cancel()
    }

    private func startDeleteRepeat() {
        stopDeleteRepeat()
        deleteStartedAt = CACurrentMediaTime()
        let timer = Timer(timeInterval: FullKeyboardEngine.repeatInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let held = CACurrentMediaTime() - self.deleteStartedAt
                guard held >= FullKeyboardEngine.repeatDelay else { return }
                self.engine.repeatDelete(heldFor: held)
                self.onKeyDown?(.delete)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        deleteTimer = timer
    }

    private func stopDeleteRepeat() {
        deleteTimer?.invalidate()
        deleteTimer = nil
    }
}

/// Drives `KeyboardKeyPlaneView`'s label fade without the display link retaining the plane.
@MainActor
private final class GlyphFadeTicker: NSObject {
    weak var plane: KeyboardKeyPlaneView?
    init(_ plane: KeyboardKeyPlaneView) { self.plane = plane }
    @objc func tick(_ link: CADisplayLink) {
        guard let plane else { return link.invalidate() }
        plane.glyphFadeTick()
    }
}

/// The pop-up balloon over a pressed key in portrait.
@MainActor
final class KeyCalloutView: UIView {
    var palette = FullKeyboardPalette(isDark: false)
    private var balloon: KeyBalloon?
    private var label = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ balloon: KeyBalloon?, label: String, style: KeyboardKeyPlaneView.LabelStyle? = nil) {
        let style = style ?? Self.letterStyle
        guard balloon != self.balloon || label != self.label || style != labelStyle else { return }
        self.balloon = balloon
        self.label = label
        labelStyle = style
        setNeedsDisplay()
    }

    /// How long the pop-up stays after the finger lifts, as Apple's does.
    static let linger: TimeInterval = 0.045

    /// The bubble's corners: Apple's on an iPhone, the iPad's floating keyboard keeping its own.
    var cornerRadius = KeyCalloutView.padCornerRadius { didSet { if cornerRadius != oldValue { setNeedsDisplay() } } }
    static let padCornerRadius: CGFloat = 12
    static let phoneCornerRadius: CGFloat = 14.3

    /// A letter in the bubble, either case.
    static let letterStyle = KeyboardKeyPlaneView.LabelStyle(size: 36.5, yOffset: 0.8)

    /// The bubble's style for a key's label: a letter's, or for a digit or symbol the key's own
    /// type scaled by the same 1.5. An iPhone's are its `look`'s.
    static func style(for label: String, look: KeyboardKeyLook?) -> KeyboardKeyPlaneView.LabelStyle {
        if let look { return look.popup(label) }
        if label.first?.isLetter == true { return letterStyle }
        let key = KeyboardKeyPlaneView.LabelStyle.symbolOverrides[label] ?? .symbol
        return KeyboardKeyPlaneView.LabelStyle(
            size: key.size * 1.5, weight: key.weight, yOffset: 0.8, caseSensitive: key.caseSensitive, shows: key.shows
        )
    }

    /// The bubble's label: iOS 27 draws a letter 36.5 pt, whatever its case, a little below the
    /// bubble's centre (fitted to the 17e's q and the 17 Pro's G); digits and symbols the key's
    /// own font scaled the same way.
    private(set) var labelStyle = KeyCalloutView.letterStyle

    override func draw(_ rect: CGRect) {
        guard let balloon, let context = UIGraphicsGetCurrentContext() else { return }
        let path = Self.path(for: balloon, cornerRadius: cornerRadius)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 1), blur: 6, color: palette.bubbleShadow.cgColor)
        context.addPath(path)
        context.setFillColor(palette.bubbleFill.cgColor)
        context.fillPath()
        context.restoreGState()
        // The system cutout's lightening gradient only makes sense on the system look;
        // a theme paints its own flat bubble.
        if palette.theme == .automatic, palette.isDark {
            // Apple's dark bubble lightens toward its bottom (63 to 85 grey).
            context.saveGState()
            context.addPath(path)
            context.clip()
            let colors = [palette.bubbleFill.cgColor, UIColor(white: 0.26, alpha: 1).cgColor, UIColor(white: 0.333, alpha: 1).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.5, 1]) {
                context.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: balloon.bubble.minY),
                    end: CGPoint(x: 0, y: balloon.bubble.maxY),
                    options: []
                )
            }
            context.restoreGState()
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: labelStyle.font,
            .foregroundColor: palette.keyText,
        ]
        let shown = labelStyle.shows ?? label
        let size = (shown as NSString).size(withAttributes: attributes)
        (shown as NSString).draw(
            at: CGPoint(x: balloon.bubble.midX - size.width / 2, y: balloon.bubble.midY - size.height / 2 + labelStyle.yOffset),
            withAttributes: attributes
        )
    }

    /// The bubble: a rounded rectangle floating over the key (iOS 27), with no stem.
    static func path(for balloon: KeyBalloon, cornerRadius: CGFloat) -> CGPath {
        UIBezierPath(roundedRect: balloon.bubble, cornerRadius: cornerRadius).cgPath
    }
}

import CoreGraphics

nonisolated enum KeyboardLayer: Equatable, Hashable, Sendable {
    case letters
    case numbers
    case symbols
}

nonisolated enum KeyboardOrientation: Equatable, Sendable {
    case portrait
    case landscape
}

nonisolated enum KeyKind: Equatable, Hashable, Sendable {
    /// Inserts its text (letters are stored lowercase; shift decides the case).
    case character(String)
    case shift
    case layerSwitch(KeyboardLayer)
    case delete
    case space
    case returnKey
    case hex
    case globe
    /// Opens the emoji panel (Settings › Keyboard › Emoji).
    case emoji
    /// Hides the keyboard, as Apple's iPad keyboard's bottom-right key does (docked iPad only).
    case dismiss
}

nonisolated struct KeyboardKey: Equatable, Sendable {
    let kind: KeyKind
    let row: Int
    /// The drawn keycap.
    let frame: CGRect
    /// The touch target. Hit frames (with `gapHitFrame`) tile the whole key area with no gaps.
    var hitFrame: CGRect
    /// The space bar's band of the gap above it, under row 3's keys over it (`buildKeys`).
    var gapHitFrame: CGRect?
    let label: String
    /// What the key types with shift instead of its character: the docked iPad's two-symbol
    /// keys (, and !, . and ?), which show both (`KeyboardLayout.padPairs`), and the Dvorak
    /// punctuation keys (<, > and :).
    var shifted: String?
    /// What pulling the key down types, drawn small above its label: Apple's key flicks on a
    /// docked iPad (`KeyboardFlicks`); nil elsewhere.
    var flick: String?

    var character: String? {
        if case .character(let text) = kind { return text }
        return nil
    }

    /// One of Settings › Keyboard › Number row's digits (`KeyboardLayout.numberRowIndex`).
    var isNumberRow: Bool { row == KeyboardLayout.numberRowIndex }
    /// Whether a touch at `point` is this key's.
    func takes(_ point: CGPoint) -> Bool { hitFrame.contains(point) || gapHitFrame?.contains(point) == true }
}

/// The pop-up balloon over a pressed key: a wider bubble joined to the key by a neck.
nonisolated struct KeyBalloon: Equatable, Sendable {
    /// iOS 27's key pop-up is a bubble floating over the key, not joined to it: 23.3 pt wider
    /// than the key, 65 pt tall, its bottom 3.5 pt above the key's top (iPhone 17e and 17 Pro
    /// simulators). Hex drew iOS 26's balloon, a 46 pt bubble on a stem that hid the key.
    static let bubbleHeight: CGFloat = 65
    /// An iPhone's from iOS 27.3's pixels: 65.7 pt tall, 68 on the Duo and 70.3 on it open and
    /// turned, 24 pt wider than the key and 3 pt above it.
    static func phoneBubbleHeight(_ posture: KeyboardPosture) -> CGFloat {
        switch posture {
        case .phone: 65.67
        case .cover, .unfoldedTall: 68
        case .unfoldedWide: 70.33
        }
    }
    static let phoneNeck: CGFloat = 3
    static let phoneExtraWidth: CGFloat = 24
    /// The gap between the bubble and the key below it.
    static let neck: CGFloat = 3.5
    static let extraWidth: CGFloat = 23.33
    /// Apple's bubble over row 1 rises above the keyboard; a keyboard extension can't draw
    /// outside its view, so there Hex's shrinks to the room it has, down to this, and overlaps
    /// the key below that.
    static let minimumBubbleHeight: CGFloat = 50

    let keyFrame: CGRect
    let bubble: CGRect

    /// Bubble centre minus key centre; nonzero when an edge key's bubble is pushed inward.
    var offsetX: CGFloat { bubble.midX - keyFrame.midX }
    /// The balloon's whole outline, bubble through key.
    var bounds: CGRect { bubble.union(keyFrame) }
}

/// Which of Apple's iPhone key planes a screen gets (`KeyboardMetrics.phonePortrait`), by its
/// height in points: Apple's keycaps and rows differ with it (iOS 27.2).
nonisolated enum KeyboardPhoneSize: Equatable, Sendable {
    /// A Home-button iPhone (the SE, 667 pt).
    case homeButton
    /// 844 to 874 pt (the 17e, 16, 17 and 17 Pro), and anything else under 900 pt.
    case regular
    /// 900 pt and taller (the Air, the Plus and Pro Max sizes).
    case large

    static func current(screenSize: CGSize) -> KeyboardPhoneSize {
        let tall = max(screenSize.width, screenSize.height)
        if tall < 700 { return .homeButton }
        return tall < 900 ? .regular : .large
    }
}

/// Which of Apple's iPad keyboards a screen gets (`KeyboardMetrics.pad`), by its shorter side in
/// points: Apple's keycaps, gaps and rows differ with it (iPadOS 27.2).
nonisolated enum KeyboardPadSize: Equatable, Hashable, Sendable {
    /// Under 800 pt: the iPad mini (744 pt).
    case mini
    /// 800 to 999 pt: the 11-inch iPads (834 pt Pro, 820 pt Air and iPad).
    case medium
    /// 1,000 pt and wider: the 13-inch iPads (1,032 pt, 1,024 pt).
    case large

    static func current(screenSize: CGSize) -> KeyboardPadSize {
        let short = min(screenSize.width, screenSize.height)
        if short < 800 { return .mini }
        return short < 1000 ? .medium : .large
    }
}

/// How an iPad shows the keyboard: docked across the bottom of the screen, or floating, where
/// iPadOS makes every keyboard 320 pt wide and draws its own globe and dictation band under it.
/// nil on an iPhone.
nonisolated enum KeyboardPadPlacement: Equatable, Hashable, Sendable {
    case docked(KeyboardPadSize)
    case floating

    /// Narrower than this the keyboard is floating (320 pt on every iPad); docked it spans the screen.
    static let floatingWidthLimit: CGFloat = 500

    /// Before the keyboard has a width (0) it counts as docked, as it mostly is.
    static func current(screenSize: CGSize, keyboardWidth: CGFloat) -> KeyboardPadPlacement {
        guard keyboardWidth > 0, keyboardWidth < floatingWidthLimit else { return .docked(.current(screenSize: screenSize)) }
        return .floating
    }

    /// iPads turn the keyboard with the screen, whose size classes stay regular either way, so
    /// the screen's shape says which way up it is: a docked keyboard spans the screen's width,
    /// so one wider than the screen's shorter side is turned (before it has a width, the
    /// screen's own bounds tell). Floating, the keyboard is the same either way.
    static func orientation(screenSize: CGSize, placement: KeyboardPadPlacement, keyboardWidth: CGFloat = 0) -> KeyboardOrientation {
        guard placement != .floating else { return .portrait }
        guard keyboardWidth > 0 else { return screenSize.width > screenSize.height ? .landscape : .portrait }
        return keyboardWidth > min(screenSize.width, screenSize.height) + 1 ? .landscape : .portrait
    }

    var isDocked: Bool { self != .floating }
}

/// Where the keyboard is shown. Every iPhone is `.phone`; the iPhone Duo (a foldable) sets
/// third-party keyboards in an inset platter, with iOS's own band above them, and Apple sizes
/// its keys there for each screen.
nonisolated enum KeyboardPosture: Equatable, Sendable {
    case phone
    /// The Duo folded: its 466 × 678 pt cover screen, either way up.
    case cover
    /// The Duo unfolded and held upright: the inner screen is wider than tall (951 × 669 pt).
    case unfoldedWide
    /// The Duo unfolded and turned: the inner screen is taller than wide (669 × 951 pt).
    case unfoldedTall

    /// The Duo's model identifier (the simulator's too).
    static let foldableModels: Set<String> = ["iPhone19,4"]

    /// The posture for a screen of `screenSize` points (as it is turned now), on a foldable or not.
    static func current(screenSize: CGSize, isFoldable: Bool) -> KeyboardPosture {
        guard isFoldable else { return .phone }
        guard min(screenSize.width, screenSize.height) >= 600 else { return .cover }
        return screenSize.width > screenSize.height ? .unfoldedWide : .unfoldedTall
    }

    /// Apple splits its keyboard on the Duo unfolded and held upright (the inner screen wider
    /// than tall); Hex does too, unless Settings › Labs › Join the keyboard when
    /// unfolded asks for the joined one. Apple's Split Keyboard preference can't be read.
    var splitsKeyboard: Bool { self == .unfoldedWide }

    /// iOS draws a band of its own above a third-party keyboard here, so the strip needs no gap
    /// under it to sit as far above the keys as Apple's predictive bar does.
    var hasSystemBand: Bool { self != .phone }

    /// How far in from the screen's side Apple's keycaps start on the Duo; nil on an iPhone,
    /// where the keyboard has the whole width.
    var appleKeyInset: CGFloat? {
        switch self {
        case .phone: nil
        // Eli's screenshots of Apple's keyboard on a Duo (iOS 27.3), at its own 3 px per point:
        // q starts 18.67 pt in on the 466 pt cover screen and 18 pt in on the 669 pt one.
        case .cover: 18.67
        // Split, 86 pt in on the 951 pt screen (`appleJoinedInsets` has the joined keyboard's).
        case .unfoldedWide: 86
        case .unfoldedTall: 18
        }
    }

    /// How far p's keycap ends from the screen's other side, where Apple's margins differ: 16 pt
    /// on the cover screen, against 18.67 before q.
    var appleTrailingKeyInset: CGFloat? { self == .cover ? 16 : appleKeyInset }

    /// Apple's keyboard on the Duo folded and turned: q starts 83 pt in from the 678 pt screen's
    /// side and p ends 80 pt from the other.
    static let appleTurnedCoverInsets: (leading: CGFloat, trailing: CGFloat) = (83, 80)

    /// Apple's joined keyboard on the Duo unfolded and held upright: q starts 85 pt in from the
    /// screen's side and p ends as far from the other.
    static let appleJoinedInsets: (leading: CGFloat, trailing: CGFloat) = (85, 85)
}

nonisolated struct KeyboardMetrics: Equatable, Sendable {
    let side: CGFloat
    let gap: CGFloat
    let rowGap: CGFloat
    let keyHeight: CGFloat
    let stripTop: CGFloat
    let stripHeight: CGFloat
    let stripBottom: CGFloat
    let keysTop: CGFloat
    let keysBottom: CGFloat
    let cornerRadius: CGFloat
    /// How much shorter row 4's keycaps are than the others: where Apple's row 4 reaches
    /// below the bottom of a third-party keyboard's view, Hex's keeps Apple's top edge.
    var bottomRowTrim: CGFloat = 0
    /// Row 4 on the letter columns, as Apple's is turned and on the Duo folded: the page key,
    /// the globe and emoji on row 1's columns from q (`bottomRowLeadColumn`), space after them,
    /// and return from this many letter pitches in (8, o's column, on a turned iPhone; 8.5, row
    /// 2's l column, on the Duo folded, where Apple's dictation key sits on m before it). nil: the
    /// iPhone's portrait row.
    var bottomRowReturnColumn: CGFloat?
    /// How many of row 1's columns row 4's first key takes from its edge without a globe key,
    /// where `bottomRowReturnColumn` places that row: 1.5 on the Duo folded, either way up,
    /// where Apple's emoji key then stands on z. With the globe, and on a turned iPhone, the keys
    /// are one letter wide each.
    var bottomRowLeadColumn: CGFloat?
    /// Row 4 on the Duo unfolded, whose keys stand on no letter column: how wide Apple's 123,
    /// globe, emoji and dictation keys are, and its return key. nil elsewhere.
    var bottomRowKeyWidths: (small: CGFloat, returnKey: CGFloat)? {
        get { bottomRowSmallWidth > 0 ? (bottomRowSmallWidth, bottomRowReturnWidth) : nil }
        set { bottomRowSmallWidth = newValue?.small ?? 0; bottomRowReturnWidth = newValue?.returnKey ?? 0 }
    }
    private var bottomRowSmallWidth: CGFloat = 0
    private var bottomRowReturnWidth: CGFloat = 0
    /// The keys' inset on the right where Apple's isn't the left's (`side`): the Duo's.
    var trailingSide: CGFloat?
    var trailing: CGFloat { trailingSide ?? side }
    /// Whether the suggestions' bar is above the keys. A field that gets no suggestions has none
    /// (`KeyboardFieldKind.showsBar`), as on Apple's keyboard: the keyboard is shorter by it, and
    /// `stripBottom` is all there is above row 1.
    var showsBar = true
    /// Shift and delete (and #+=, 123 on row 3) as a share of a letter's width, where it isn't
    /// the portrait rule (`KeyboardLayout.modifierWidth`): 1.33 turned, as Apple's on every iPhone.
    var modifierLetterRatio: CGFloat?
    /// The iPad keyboard these metrics are for (`KeyboardMetrics.pad`); nil on an iPhone.
    var pad: KeyboardPadPlacement?
    /// Docked on an iPad, the width of a cell in a held key's accent menu, as Apple's is there
    /// (`AccentMenu.padArrangement`); nil elsewhere, where a cell is the held key's width.
    var accentCellWidth: CGFloat?
    /// Settings › Keyboard › Number row: the keycap height of the row of 1 to 0 above row 1
    /// (`withNumberRow()`), with a row gap under it; 0 without it.
    var numberRowHeight: CGFloat = 0
    /// The strip is Apple's prediction bar (`withAppleBar(turned:)`): as thick as Apple's, its
    /// words on Apple's line and a pending word in Apple's cell-wide bubble.
    var appleBar = false

    /// Apple's keycap corners, by the area they cut from the key's corner against keys Hex drew at
    /// known radii (iOS 27.3): 14.5 pt² on every iPhone, upright or turned, 22.3 on the Duo closed
    /// and 32.7 on it open.
    static let keyCornerRadius: CGFloat = 8
    static let duoClosedCornerRadius: CGFloat = 9.95
    static let duoOpenCornerRadius: CGFloat = 12
    static let padCornerRadius: CGFloat = 7.9

    /// iPhone portrait key geometry, as Apple's keyboard draws it beside Hex in the same field
    /// (iOS 27.2) on an 844 to 874 pt iPhone (17e, 17, 17 Pro): 43 pt keycaps on a 54 pt row
    /// pitch, row 1 on the same line on screen. Apple's row 4 ends 4 pt below where a
    /// third-party keyboard's view ends, so those 4 pt come out of all four rows alike (Ryan's
    /// call after two TestFlight testers found the space bar short, build 126): 42 pt keycaps
    /// with Apple's 11 pt gaps, row 1's top on Apple's, rows 2 to 4 1, 2 and 3 pt above Apple's,
    /// and row 4 ending on the view's bottom edge: 4 × 42 pt + 3 × 11 pt = 201 pt of keys under
    /// the strip. (Row 4 used to keep Apple's top edge and be 4 pt shorter than the others.)
    static let portrait = KeyboardMetrics(
        side: 6.5, gap: 6, rowGap: 11, keyHeight: 42,
        stripTop: 0, stripHeight: stripBarHeight, stripBottom: stripGap,
        keysTop: 0, keysBottom: 0, cornerRadius: keyCornerRadius
    )

    /// Upright on iOS 26 (iPhone 12, 16 and 17 Pro, iOS 26.5, beside Hex in the same field): the
    /// same keycaps, pitch and prediction bar, but Apple's panel is 7 pt taller under the keys, so
    /// every row is 7 pt higher and row 4 is whole, ending 3 pt above where a third-party
    /// keyboard's view ends: 46 pt + 208 pt of keys (4 × 43 pt + 3 × 11 pt + 3 pt) = 254 pt.
    static let portraitIOS26 = KeyboardMetrics(
        side: 6.5, gap: 6, rowGap: 11, keyHeight: 43,
        stripTop: 0, stripHeight: stripBarHeight, stripBottom: stripGap,
        keysTop: 0, keysBottom: 3, cornerRadius: keyCornerRadius
    )

    /// Whether Apple's iPhone keyboard draws iOS 26's rows (`KeyboardLanguage.systemMajorVersion`):
    /// on iOS 26 (iOS 26.2 to 26.5 simulators, black box) its panel is 7 pt taller under the keys
    /// on an 844 to 874 pt iPhone and 2 pt shorter on a 900 pt or taller one, and turned its keys
    /// are smaller (`landscapeIOS26`). iOS 18 is unmeasured (no simulator runtime) and keeps the
    /// iOS 27 rows Hex always drew there. The SE, the Duo and the iPad keep one set of metrics.
    static var appleRowsAreIOS26: Bool { KeyboardLanguage.systemMajorVersion == 26 }

    /// Turned, iOS draws no band above the keyboard (iPhone 17 Pro Max, iOS 27.2): Apple's keycaps
    /// start 50 pt below the panel's edge, so the strip is 42 pt and the same gap.
    static let landscapeStripHeight: CGFloat = 42

    /// The other iPhones' key planes (`KeyboardPhoneSize`), measured the same way: a Home-button
    /// iPhone (SE) has 42 pt keycaps on a 54 pt pitch and 4 pt under row 4; one 900 pt or taller
    /// (Air, Pro Max) 45 pt keycaps on a 56 pt pitch and 7 pt under row 4, 5 pt on iOS 26 (Air and
    /// 17 Pro Max, iOS 26.5: every row 2 pt lower, 264 pt in all).
    static func phonePortrait(_ size: KeyboardPhoneSize) -> KeyboardMetrics {
        switch size {
        case .regular:
            return appleRowsAreIOS26 ? .portraitIOS26 : .portrait
        case .homeButton:
            return KeyboardMetrics(
                side: 6.5, gap: 6, rowGap: 12, keyHeight: 42,
                stripTop: 0, stripHeight: stripBarHeight, stripBottom: stripGap,
                keysTop: 0, keysBottom: 4, cornerRadius: keyCornerRadius
            )
        case .large:
            return KeyboardMetrics(
                side: 6.5, gap: 6, rowGap: 11, keyHeight: 45,
                stripTop: 0, stripHeight: stripBarHeight, stripBottom: stripGap,
                keysTop: 0, keysBottom: appleRowsAreIOS26 ? 5 : 7, cornerRadius: keyCornerRadius
            )
        }
    }

    /// Turned, Apple's keys are the same on every iPhone (17e, 17 Pro, Air, 17 Pro Max and SE,
    /// iOS 27.2, beside Hex in the same field): 32 pt keycaps on a 40 pt pitch, row 4 ending
    /// 2 pt above the bottom of a third-party keyboard's view, 8 pt corners, and row 4 on the
    /// letter columns. Under the strip: 50 pt + 154 pt of keys (4 × 32 pt + 3 × 8 pt + 2 pt) =
    /// 204 pt. Hex drew iOS 26's 27.5 pt keys on a 35.5 pt pitch, 187 pt in all, every row
    /// 2 to 17 pt below Apple's.
    static let landscape = KeyboardMetrics(
        side: 4, gap: 6, rowGap: 8, keyHeight: 32,
        stripTop: 0, stripHeight: landscapeStripHeight, stripBottom: stripGap,
        keysTop: 0, keysBottom: 2, cornerRadius: keyCornerRadius, bottomRowReturnColumn: 8,
        modifierLetterRatio: 1.33
    )

    /// Turned on iOS 26 (iPhone 12, 16, 17 Pro, Air and 17 Pro Max, iOS 26.5): iOS 26's 27.33 pt
    /// keycaps on a 35.33 pt pitch, row 4 ending 4 pt above the view's bottom, in iOS 27's
    /// columns: 50 pt + 137.33 pt of keys (4 × 27.33 pt + 3 × 8 pt + 4 pt) = 187.33 pt, whose top
    /// edge meets Apple's panel edge.
    static let landscapeIOS26 = KeyboardMetrics(
        side: 4, gap: 6, rowGap: 8, keyHeight: 82.0 / 3,
        stripTop: 0, stripHeight: landscapeStripHeight, stripBottom: stripGap,
        keysTop: 0, keysBottom: 4, cornerRadius: keyCornerRadius, bottomRowReturnColumn: 8,
        modifierLetterRatio: 1.33
    )

    /// Turned, a Home-button iPhone (the SE) sets Apple's keys 72 pt in from each side, 47 pt
    /// wide, with 4 pt under row 4; Hex's ran to 4 pt from the edges, 60.5 pt wide.
    static let homeButtonLandscape: KeyboardMetrics = {
        var m = landscape.with(side: 72)
        m = KeyboardMetrics(
            side: m.side, gap: m.gap, rowGap: m.rowGap, keyHeight: m.keyHeight,
            stripTop: m.stripTop, stripHeight: m.stripHeight, stripBottom: m.stripBottom,
            keysTop: m.keysTop, keysBottom: 4, cornerRadius: m.cornerRadius,
            bottomRowReturnColumn: m.bottomRowReturnColumn, modifierLetterRatio: m.modifierLetterRatio
        )
        return m
    }()

    /// iPad keys, measured beside Apple's keyboard in the same field (iPadOS 27.2 simulator: iPad
    /// mini A17 Pro, iPad Pro 11-inch and 13-inch M5). Docked, Hex keeps the iPhone's rows, and
    /// Apple's key heights, row pitch, gaps and side insets put its four rows exactly on Apple's
    /// bottom four (letters and the bottom row; the 13-inch's number row has none in Hex yet),
    /// counted up from the screen's bottom: iPadOS leaves 20 pt empty under a third-party
    /// keyboard's view and 3 pt under Apple's. Above the rows the strip is Apple's 44 pt bar with
    /// the words centred; above that, `padClearance` decides whether Hex keeps the shortcut bar's
    /// room clear (`padKeepsShortcutBarClear`). Floating, iPadOS draws no bar above the keyboard
    /// and its own band below, and Hex is Apple's floating keyboard: the strip as its 44 pt bar,
    /// then the same rows and the same 271 pt.
    static func pad(_ placement: KeyboardPadPlacement, orientation: KeyboardOrientation) -> KeyboardMetrics {
        func docked(
            side: CGFloat, gap: CGFloat, keyHeight: CGFloat, rowGap: CGFloat, stripBottom: CGFloat, keysBottom: CGFloat, accentCell: CGFloat
        ) -> KeyboardMetrics {
            KeyboardMetrics(
                side: side, gap: gap, rowGap: rowGap, keyHeight: keyHeight,
                stripTop: padKeepsShortcutBarClear ? padClearance : 0, stripHeight: insetStripHeight, stripBottom: stripBottom,
                keysTop: 0, keysBottom: keysBottom, cornerRadius: padCornerRadius, pad: placement,
                accentCellWidth: accentCell
            )
        }
        let landscape = orientation == .landscape
        switch placement {
        case .floating:
            // 26 pt keycaps on a 54.3 pt pitch 4 pt in from the 320 pt view, shift and delete
            // 35.5 pt, row 1 55.5 pt below the top of Apple's bar (Hex's view draws half a point
            // lower in iPadOS's floating platter than its frame says, so 11 pt under the strip)
            // and row 4 14.75 pt above the view's bottom.
            return KeyboardMetrics(
                side: 4, gap: 6, rowGap: 16.08, keyHeight: 38.25,
                stripTop: 0, stripHeight: insetStripHeight, stripBottom: 11,
                keysTop: 0, keysBottom: 14.75, cornerRadius: padCornerRadius,
                modifierLetterRatio: 1.375, pad: placement
            )
        // Row 4 ends 28 pt above the screen (portrait) and 29.8 pt (landscape): 64.5 and 85.8 pt pitches.
        // Apple's accent cells there: 30 and 46.5 pt on the mini, 31 and 43.5 on the 11-inch,
        // 34.5 and 45.5 on the 13-inch.
        case .docked(.mini):
            return landscape
                ? docked(side: 7, gap: 14, keyHeight: 74.67, rowGap: 11.17, stripBottom: 11, keysBottom: 9.83, accentCell: 46.5)
                : docked(side: 6, gap: 12, keyHeight: 55.5, rowGap: 9, stripBottom: 8, keysBottom: 8, accentCell: 30)
        case .docked(.medium):
            return landscape
                ? docked(side: 15, gap: 14, keyHeight: 73.67, rowGap: 12.17, stripBottom: 11, keysBottom: 10.83, accentCell: 43.5)
                : docked(side: 9, gap: 10, keyHeight: 55.5, rowGap: 9, stripBottom: 8, keysBottom: 8, accentCell: 31)
        // Row 4 ends 23.8 pt and 24 pt above the screen: 68.2 and 88 pt pitches.
        case .docked(.large):
            return landscape
                ? docked(side: 5, gap: 10, keyHeight: 79, rowGap: 9, stripBottom: 9, keysBottom: 4, accentCell: 45.5)
                : docked(side: 3.5, gap: 7, keyHeight: 61.17, rowGap: 7, stripBottom: 7, keysBottom: 3.83, accentCell: 34.5)
        }
    }

    /// The room a docked iPad keyboard keeps clear above its strip, for iPadOS's shortcut bar.
    static let padClearance: CGFloat = 44

    /// Whether iPadOS draws its own shortcut bar (undo, redo, paste, and the app's buttons) over a
    /// docked keyboard's top instead of above it. It did in some apps on iPadOS 26 (Notes on an
    /// iPad mini, iPadOS 26.6, TestFlight: its buttons reached about 40 pt down and covered the
    /// strip), so Hex kept the bar's room clear there. On iPadOS 27 it draws the bar above the
    /// keyboard — Safari on an 11-inch iPad Pro, iPadOS 27.2.1 (#3744), puts it in the platter's
    /// own band and Hex's 44 pt sat empty, a third of the space the reporter called wasted — so
    /// only iPadOS 26 needs the room. Only this band changes: the rows are counted up from the
    /// view's bottom, so every key stays exactly where it was.
    static var padKeepsShortcutBarClear: Bool { KeyboardLanguage.systemMajorVersion < 27 }

    /// `windowInset` is how far iOS set the keyboard in from each side of the screen (the Duo).
    /// `pad` is the iPad keyboard to draw, nil on an iPhone. `numberRow` adds Settings ›
    /// Keyboard › Number row's band above row 1, on an iPhone only (the iPad keeps Apple's rows).
    /// `joinsUnfoldedKeyboard` is Settings › Labs › Join the keyboard when unfolded: the
    /// Duo unfolded upright draws its joined rows rather than the split keyboard's.
    static func `for`(
        _ orientation: KeyboardOrientation,
        innerWidth: CGFloat? = nil,
        posture: KeyboardPosture = .phone,
        windowInset: CGFloat = 0,
        phoneSize: KeyboardPhoneSize = .regular,
        pad: KeyboardPadPlacement? = nil,
        numberRow: Bool = false,
        joinsUnfoldedKeyboard: Bool = false,
        showsBar: Bool = true
    ) -> KeyboardMetrics {
        var rows = letterRows(
            orientation, innerWidth: innerWidth, posture: posture, windowInset: windowInset,
            phoneSize: phoneSize, pad: pad, joinsUnfoldedKeyboard: joinsUnfoldedKeyboard
        )
        // A floating iPad keyboard keeps its bar, which has its Hex key, in every field.
        if !showsBar, pad != .floating { rows = rows.withoutBar(orientation, posture: posture) }
        return numberRow && pad == nil ? rows.withNumberRow() : rows
    }

    /// The room above row 1 in a field with no bar: Apple's (iOS 27.3), or as far above its keycaps
    /// as row 1 takes taps under a bar while you type (`FullKeyboardEngine.takesStripTouch`: the gap
    /// under the bar and the bar's bottom 8 pt), whichever is more. iOS never delivers a tap above a
    /// third-party keyboard's view, so with less room high taps on the top row type nothing.
    ///
    /// Apple's is 25 pt on an upright iPhone and 6 turned, and 13 pt in the Duo's platter either way
    /// up, of which iOS draws 5 pt upright and 7 pt turned above Hex's view.
    /// On a docked iPad it is 25 pt either way up (iPadOS 27.3, undo, redo and paste turned off by the
    /// app), none of it drawn by iPadOS; its bar gives row 1 at most 19 pt.
    static func topGapWithoutBar(_ orientation: KeyboardOrientation, posture: KeyboardPosture, pad: KeyboardPadPlacement? = nil) -> CGFloat {
        if pad != nil { return 25 }
        if orientation == .landscape { return posture == .phone ? 14 : 8 }
        return switch posture {
        case .phone: 25
        case .cover: 16
        case .unfoldedTall, .unfoldedWide: 8
        }
    }

    private func withoutBar(_ orientation: KeyboardOrientation, posture: KeyboardPosture) -> KeyboardMetrics {
        var m = rebuilt(stripTop: 0, stripHeight: 0, stripBottom: Self.topGapWithoutBar(orientation, posture: posture, pad: pad))
        m.appleBar = false
        m.showsBar = false
        return m
    }

    /// These metrics for a panel over the whole keyboard (emoji, Clipboard history), whose top row
    /// stands where the bar does: with no bar, Apple's 44 pt row comes out of the panel's own room.
    var forPanel: KeyboardMetrics {
        guard !showsBar else { return self }
        return rebuilt(stripHeight: Self.appleBarHeight, stripBottom: 0)
    }

    /// The number row's pitch as a share of the letter rows': Apple's iPhone keyboard has no
    /// number row to copy, and SwiftKey's iPhone layout gives its number row 0.85 of a letter
    /// row (Gboard's iPhone keyboard has none, only digits held on row 1). Hex keeps its row gap
    /// under the row, so the keycaps are what's left: 34.9 pt on the 17 Pro's 54 pt pitch, 26 pt
    /// turned. Each key's touch target still runs from the strip's gap to half the gap below
    /// (48.4 pt tall on the 17 Pro), above Apple's 44 pt minimum.
    static let numberRowPitchRatio: CGFloat = 0.85

    /// These metrics with the number row above row 1: the keyboard grows upward by its pitch,
    /// and everything from row 1 down stays where it was.
    func withNumberRow() -> KeyboardMetrics {
        var m = self
        m.numberRowHeight = Self.numberRowPitchRatio * (keyHeight + rowGap) - rowGap
        return m
    }

    /// The number row's keycaps and the gap under them; 0 without it.
    var numberRowPitch: CGFloat { numberRowHeight > 0 ? numberRowHeight + rowGap : 0 }

    private static func letterRows(
        _ orientation: KeyboardOrientation,
        innerWidth: CGFloat?,
        posture: KeyboardPosture,
        windowInset: CGFloat,
        phoneSize: KeyboardPhoneSize,
        pad: KeyboardPadPlacement?,
        joinsUnfoldedKeyboard: Bool
    ) -> KeyboardMetrics {
        if let pad { return .pad(pad, orientation: orientation) }
        let base: KeyboardMetrics
        if orientation == .landscape {
            if posture != .phone {
                base = .landscape
            } else if phoneSize == .homeButton {
                base = .homeButtonLandscape
            } else {
                base = appleRowsAreIOS26 ? .landscapeIOS26 : .landscape
            }
        } else if posture == .phone {
            let phone = phonePortrait(phoneSize)
            // Apple's keys start 6.5 pt in on every iPhone from the SE's 375 pt up.
            let side: CGFloat = (innerWidth ?? 402) >= 370 ? 6.5 : 3.0
            base = side == phone.side ? phone : phone.with(side: side)
        } else {
            base = .portrait
        }
        guard posture != .phone else {
            return Self.appleBarIsMeasured ? base.withAppleBar(turned: orientation == .landscape) : base
        }

        // The Duo: Apple's row pitch for each screen (56 pt folded, 63.7 pt unfolded upright,
        // 55.1 pt unfolded and turned), keycaps starting where Apple's do, and no gap under the
        // strip. The unfolded pitches were measured off #3683's screenshots beside Apple's
        // keyboard in the same field (iOS 27.3: rows at 637, 701, 764.7 and 828.3 pt on the
        // 951 pt-tall screen, 49.3 pt keycaps; 441.3, 496.7, 551.7 and 606.7 on the 669 pt-tall
        // one, 41.4 pt keycaps). The 4 pt a row Hex drew short there left its keys above Apple's
        // and its keyboard 17 pt shorter, the issue's "shorter, and the rows spaced slightly
        // closer together".
        // Folded and turned, Eli's screenshot of Apple's keyboard (iOS 27.3) has rows at 290,
        // 332.3, 374.7 and 416.7 pt on the 466 pt-tall screen, 33.3 pt keycaps 7 pt apart. Apple's
        // is sometimes 4 pt higher and starts 80 pt in; Hex keeps the lower place.
        let coverTurned = posture == .cover && orientation == .landscape
        var keyHeight = base.keyHeight
        var rowGap = base.rowGap
        var gap = base.gap
        if orientation == .portrait {
            switch posture {
            case .unfoldedTall:
                keyHeight = 49.6
                rowGap = 14.1
                gap = 9
            case .unfoldedWide:
                keyHeight = joinsUnfoldedKeyboard ? 42.2 : 41.7
                rowGap = joinsUnfoldedKeyboard ? 13 : 13.4
                if joinsUnfoldedKeyboard { gap = 10 }
            case .cover:
                keyHeight = 45
                rowGap = 11
            case .phone:
                break
            }
        } else if coverTurned {
            keyHeight = 33.3
            rowGap = 8.9
            gap = 7
        }
        // Joined on the Duo unfolded upright, the keys stand where Apple's joined ones do. The split
        // keyboard's 86 pt are measured from the screen's edge and include the platter's 75 pt
        // window inset, so they leave 11 pt inside the view.
        let joinedWide = posture == .unfoldedWide && joinsUnfoldedKeyboard
        let side: CGFloat
        var trailingSide: CGFloat?
        if coverTurned {
            side = max(0, KeyboardPosture.appleTurnedCoverInsets.leading - windowInset)
            trailingSide = max(0, KeyboardPosture.appleTurnedCoverInsets.trailing - windowInset)
        } else if orientation == .landscape {
            side = base.side
        } else {
            let leading = joinedWide ? KeyboardPosture.appleJoinedInsets.leading : posture.appleKeyInset ?? base.side
            let trailing = joinedWide ? KeyboardPosture.appleJoinedInsets.trailing : posture.appleTrailingKeyInset ?? base.side
            side = max(0, leading - windowInset)
            trailingSide = max(0, trailing - windowInset)
        }
        // Measured folded and upright only; unfolded, and folded in landscape, the strip is still
        // Apple's whole bar right on the keys. Folded and upright (iOS 27.2 simulator, beside
        // Apple's keyboard). Where Apple's row 4 ends above the bottom of
        // Hex's view, from Eli's screenshots on a Duo (iOS 27.3): 4 pt folded and upright, right on
        // it folded and turned, 3.3 pt on the screen taller than wide and 4.33 pt on the wide one
        // joined (rows at 441, 496.3, 551.7 and 606.7); split, 4 pt (#3683's).
        let coverPortrait = posture == .cover && orientation == .portrait
        let keysBottom: CGFloat = posture == .cover
            ? (coverTurned ? 0 : 4)
            : orientation == .portrait
                ? (posture == .unfoldedTall ? 3.3 : joinedWide ? 4.33 : 4)
                : base.keysBottom
        var duo = KeyboardMetrics(
            side: side, gap: gap, rowGap: rowGap, keyHeight: keyHeight,
            stripTop: base.stripTop,
            stripHeight: coverPortrait ? coverStripHeight : insetStripHeight,
            stripBottom: coverPortrait ? stripGap : 0,
            keysTop: base.keysTop,
            keysBottom: keysBottom,
            cornerRadius: posture == .cover ? duoClosedCornerRadius : duoOpenCornerRadius,
            bottomRowReturnColumn: posture == .cover ? 8.5 : base.bottomRowReturnColumn,
            bottomRowLeadColumn: posture == .cover ? 1.5 : base.bottomRowLeadColumn,
            modifierLetterRatio: coverTurned ? 1.348 : base.modifierLetterRatio
        )
        duo.trailingSide = trailingSide
        if orientation == .portrait, posture == .unfoldedTall {
            duo.bottomRowKeyWidths = (51, 81)
            duo.modifierLetterRatio = 1.346
        } else if orientation == .portrait, joinedWide {
            duo.bottomRowKeyWidths = (63.9, 101)
            duo.modifierLetterRatio = 1.342
        }
        return duo
    }

    private func with(side: CGFloat) -> KeyboardMetrics { rebuilt(side: side) }

    /// These metrics with a field or two changed and the rest kept.
    func rebuilt(side: CGFloat? = nil, stripTop: CGFloat? = nil, stripHeight: CGFloat? = nil, stripBottom: CGFloat? = nil) -> KeyboardMetrics {
        var m = KeyboardMetrics(
            side: side ?? self.side, gap: gap, rowGap: rowGap, keyHeight: keyHeight,
            stripTop: stripTop ?? self.stripTop, stripHeight: stripHeight ?? self.stripHeight, stripBottom: stripBottom ?? self.stripBottom,
            keysTop: keysTop, keysBottom: keysBottom, cornerRadius: cornerRadius,
            bottomRowTrim: bottomRowTrim, bottomRowReturnColumn: bottomRowReturnColumn,
            bottomRowLeadColumn: bottomRowLeadColumn,
            modifierLetterRatio: modifierLetterRatio, pad: pad, accentCellWidth: accentCellWidth,
            numberRowHeight: numberRowHeight
        )
        m.keepRest(of: self)
        return m
    }

    /// What `rebuilt` and `fitted` never change.
    private mutating func keepRest(of other: KeyboardMetrics) {
        appleBar = other.appleBar
        showsBar = other.showsBar
        trailingSide = other.trailingSide
        bottomRowKeyWidths = other.bottomRowKeyWidths
    }

    /// These metrics with the keys fitted into a view `height` tall, where iOS gives the keyboard
    /// less than it asked for (TestFlight, Spotlight on an iPhone 17 Pro Max, iOS 27.3: the view
    /// ended about 20 pt short and row 4 fell below it, under iOS's globe band). The strip keeps
    /// its size; the keycaps and the gaps between rows shrink alike, the number row's too.
    /// Unchanged at full height, and while the room for the keys is under half theirs (no
    /// height yet, or a passing one).
    func fitted(toHeight height: CGFloat) -> KeyboardMetrics {
        // Apple's bar gives up its room over the 38 pt strip first, so the keys stay whole.
        if appleBar, height < totalHeight - 0.5, stripHeight > Self.stripBarHeight,
           height - stripArea + stripHeight - Self.stripBarHeight >= keysArea / 2 {
            let give = min(stripHeight - Self.stripBarHeight, totalHeight - height)
            return rebuilt(stripHeight: stripHeight - give).fitted(toHeight: height)
        }
        let keys = height - stripArea
        guard height < totalHeight - 0.5, keys >= keysArea / 2 else { return self }
        let scale = (keys - keysTop - keysBottom + bottomRowTrim) / (4 * keyHeight + 3 * rowGap + numberRowPitch)
        var fitted = KeyboardMetrics(
            side: side, gap: gap, rowGap: rowGap * scale, keyHeight: keyHeight * scale,
            stripTop: stripTop, stripHeight: stripHeight, stripBottom: stripBottom,
            keysTop: keysTop, keysBottom: keysBottom, cornerRadius: cornerRadius,
            bottomRowTrim: bottomRowTrim, bottomRowReturnColumn: bottomRowReturnColumn,
            bottomRowLeadColumn: bottomRowLeadColumn,
            modifierLetterRatio: modifierLetterRatio, pad: pad, accentCellWidth: accentCellWidth,
            numberRowHeight: numberRowHeight * scale
        )
        fitted.keepRest(of: self)
        return fitted
    }

    var stripArea: CGFloat { stripTop + stripHeight + stripBottom }
    /// Row 4's keycap height.
    var bottomRowHeight: CGFloat { keyHeight - bottomRowTrim }
    var keysArea: CGFloat { keysTop + numberRowPitch + 4 * keyHeight + 3 * rowGap + keysBottom - bottomRowTrim }
    var totalHeight: CGFloat { stripArea + keysArea }
}

/// Pure geometry of the full keyboard: every key's frame and touch target for one width,
/// layer and field kind. Coordinates are in the keyboard view, strip included.
/// Where the full keyboard's Hex key sits: on an iPhone right of the space bar, just left of
/// return, where Apple's dictation key is on the Duo, in every field and on every page; docked on
/// an iPad left of the space bar; and in the strip of a floating iPad keyboard, at the end
/// Settings › Keyboard › Hex key picks.
nonisolated enum HexKeyPlacement: String, CaseIterable, Sendable {
    case rightOfSpace
    case leftOfSpace
    case stripLeading
    case stripTrailing


    var isInStrip: Bool { self == .stripLeading || self == .stripTrailing }
}

nonisolated struct KeyboardLayout: Equatable, Sendable {
    /// Shift, delete, #+= and 123 on row 3 (and the Duo's globe and emoji keys) from the letter
    /// pitch: Apple's are 1.227 pitches less 3 pt on every iPhone (45.5 pt on the 17 Pro's
    /// 39.5 pt pitch, 50.2 on the Pro Max's 43.3, 42 on the SE's 36.8; iOS 27.2). A fixed
    /// 1.34 letters was half a point narrow on the 17 Pro.
    static func modifierWidth(letterWidth: CGFloat, gap: CGFloat, metrics: KeyboardMetrics? = nil) -> CGFloat {
        if let ratio = metrics?.modifierLetterRatio { return ratio * letterWidth }
        return 1.227 * (letterWidth + gap) - 3
    }

    /// Row 3's modifier width in this layout (`modifierWidth(letterWidth:gap:)`).
    var modifierWidth: CGFloat { Self.modifierWidth(letterWidth: letterWidth, gap: metrics.gap, metrics: metrics) }
    static let bottomSwitchWidthRatio: CGFloat = 1.56
    static let returnWidthRatio: CGFloat = 2.40
    static let compactReturnWidthRatio: CGFloat = 2.18

    let width: CGFloat
    let orientation: KeyboardOrientation
    let layer: KeyboardLayer
    let field: KeyboardFieldKind
    let showsGlobe: Bool
    let showsEmoji: Bool
    let horizontalInset: CGFloat
    let language: KeyboardLanguage
    /// The letters' arrangement (Settings › Keyboard › Languages › Layout): `language`'s own
    /// unless it offers the one asked for.
    let letters: KeyboardLetterLayout
    let posture: KeyboardPosture
    /// Settings › Labs › Join the keyboard when unfolded: the Duo unfolded upright
    /// draws one keyboard rather than Apple's split one.
    let joinsUnfoldedKeyboard: Bool
    /// Settings › Labs › Dvorak punctuation keys: English's Dvorak letters gain comma
    /// and period on row 1 and a semicolon by the space bar. False on every other arrangement,
    /// and on a docked iPad, so those layouts are the same with the experiment on or off.
    let dvorakPunctuation: Bool
    /// Settings › Labs › Comma and period keys: a comma just left of the space bar and a
    /// period just right of it on an iPhone's letters page in a text field. False where the
    /// experiment never draws them (other pages and fields, web search's with its own `.` among
    /// them, an iPad, and Dvorak letters with Dvorak punctuation, which puts them on row 1). True
    /// even where the space bar has no room and they are skipped, so a bar too narrow is key for
    /// key the same either way.
    let commaPeriodKeys: Bool
    /// Settings › Labs › No comma key: the comma is left off everywhere Hex draws one of its own
    /// (the keys beside space above, and the 123 and #+= pages' punctuation row), and the period
    /// stays. A docked iPad's Apple rows keep the keys Apple draws.
    let noCommaKey: Bool
    /// Where the Hex key sits. The one asked for (Settings › Keyboard › Hex key) counts only on a
    /// floating iPad keyboard; an iPhone and a docked iPad have one place each.
    let hexPlacement: HexKeyPlacement
    let metrics: KeyboardMetrics
    let keys: [KeyboardKey]
    /// The two halves' inner edges while the keyboard is split (the Duo unfolded upright, as
    /// Apple's is there); nil otherwise.
    let split: SplitGeometry?
    /// Docked on an iPad, its letter keys' width (`padLetterWidth(innerWidth:...)`); nil elsewhere.
    let padLetterWidth: CGFloat?
    /// Settings › Labs › Tools in the bar: the arrow's cell, at the strip's end away from the Hex
    /// key, comes off the suggestion slots (`StripToolsView.cellWidth`). 0 while it's off.
    var stripToolsWidth: CGFloat = 0

    init(
        width: CGFloat,
        orientation: KeyboardOrientation = .portrait,
        layer: KeyboardLayer = .letters,
        field: KeyboardFieldKind = .text,
        showsGlobe: Bool = false,
        showsEmoji: Bool = false,
        horizontalInset: CGFloat = 0,
        language: KeyboardLanguage = .english,
        letters: KeyboardLetterLayout? = nil,
        posture: KeyboardPosture = .phone,
        windowInset: CGFloat = 0,
        hexPlacement: HexKeyPlacement = .stripTrailing,
        phoneSize: KeyboardPhoneSize = .regular,
        pad: KeyboardPadPlacement? = nil,
        numberRow: Bool = false,
        joinsUnfoldedKeyboard: Bool = false,
        dvorakPunctuation: Bool = false,
        commaPeriodKeys: Bool = false,
        noCommaKey: Bool = false,
        showsBar: Bool = true,
        availableHeight: CGFloat? = nil
    ) {
        self.width = width
        // Apple's docked iPad German is QWERTZ without ü, ö and ä, which it holds on u, o and a
        // (iPad mini, iPadOS 27.2), as Hex's plain QWERTZ does.
        let offered = language.offered(letters)
        let letters = pad?.isDocked == true && language == .german && offered == .own ? .qwertz : offered
        self.letters = letters
        // On an iPhone and docked on an iPad the Hex key is on the bottom row, where Apple's
        // dictation key is on the Duo and the iPad.
        let hexPlacement: HexKeyPlacement = switch pad {
        case nil: .rightOfSpace
        case .docked: .leftOfSpace
        case .floating: hexPlacement
        }
        self.hexPlacement = hexPlacement
        self.orientation = orientation
        self.layer = layer
        self.field = field
        self.showsGlobe = showsGlobe
        self.showsEmoji = showsEmoji
        self.horizontalInset = max(0, horizontalInset)
        self.language = language
        self.posture = posture
        self.joinsUnfoldedKeyboard = joinsUnfoldedKeyboard
        // Apple's own keys stand in for these on every other arrangement, and docked on an iPad.
        self.dvorakPunctuation = dvorakPunctuation && pad?.isDocked != true && letters == .dvorak
        // An iPhone's letters page in a text field only (not web search, whose `.` is Apple's),
        // and not where Dvorak punctuation already puts comma and period on row 1.
        self.commaPeriodKeys = commaPeriodKeys && pad == nil && layer == .letters && field == .text
            && !self.dvorakPunctuation
        self.noCommaKey = noCommaKey
        let innerWidth = width - 2 * self.horizontalInset
        var metrics = KeyboardMetrics.for(
            orientation, innerWidth: innerWidth, posture: posture, windowInset: windowInset, phoneSize: phoneSize, pad: pad,
            numberRow: numberRow, joinsUnfoldedKeyboard: joinsUnfoldedKeyboard, showsBar: showsBar
        )
        if let availableHeight { metrics = metrics.fitted(toHeight: availableHeight) }
        self.metrics = metrics
        if field.isNumberPad, metrics.pad == nil {
            padLetterWidth = nil
            split = nil
            keys = Self.buildNumberPadKeys(
                width: width, metrics: metrics, orientation: orientation, posture: posture, phoneSize: phoneSize,
                decimal: field == .decimalPad, showsGlobe: showsGlobe, inset: self.horizontalInset,
                joinsUnfoldedKeyboard: joinsUnfoldedKeyboard
            )
            return
        }
        // An iPad's number fields keep the 123 page without an ABC escape key.
        if metrics.pad?.isDocked == true {
            padLetterWidth = Self.padLetterWidth(innerWidth: innerWidth, metrics: metrics, layer: layer, language: language, letters: letters)
            self.keys = Self.buildPadKeys(
                width: width, metrics: metrics, orientation: orientation, layer: layer, field: field,
                showsGlobe: showsGlobe, showsEmoji: showsEmoji, inset: self.horizontalInset, language: language, letters: letters
            )
            self.split = nil
            return
        }
        let rowsField: KeyboardFieldKind = field.isNumberPad && metrics.pad == nil ? .text : field
        padLetterWidth = nil
        if posture.splitsKeyboard, orientation == .portrait, !joinsUnfoldedKeyboard {
            let built = Self.buildSplitKeys(
                width: width,
                metrics: metrics,
                layer: layer,
                field: rowsField,
                showsGlobe: showsGlobe,
                showsEmoji: showsEmoji,
                inset: self.horizontalInset,
                language: language,
                letters: letters,
                hexPlacement: hexPlacement,
                dvorakPunctuation: self.dvorakPunctuation,
                commaPeriodKeys: self.commaPeriodKeys,
                noCommaKey: self.noCommaKey
            )
            self.keys = built.keys
            self.split = built.split
        } else {
            var built = Self.buildKeys(
                width: width,
                metrics: metrics,
                layer: layer,
                field: rowsField,
                showsGlobe: showsGlobe,
                showsEmoji: showsEmoji,
                inset: self.horizontalInset,
                language: language,
                letters: letters,
                hexPlacement: hexPlacement,
                posture: posture,
                dvorakPunctuation: self.dvorakPunctuation,
                commaPeriodKeys: self.commaPeriodKeys,
                noCommaKey: self.noCommaKey
            )
            // Settings › Labs › Numbers on row 1: an iPhone's top-row letters flick 1 to 0 (a
            // docked iPad's flicks come from its own rows, `KeyboardPadRows`).
            if posture == .phone, metrics.pad == nil, orientation == .portrait, KeyboardFlicks.onPhone {
                KeyboardFlicks.addPhoneDigits(to: &built, layer: layer)
            }
            self.keys = built
            self.split = nil
        }
    }

    var isSplit: Bool { split != nil }

    /// Whether this layout's keys carry key flicks and a pull down types them: a docked iPad
    /// with Settings › Keyboard › Key flicks on, or an upright iPhone with Settings › Labs ›
    /// Numbers on row 1 on (`KeyboardFlicks.onPhone`). Turned, the phone's 32 pt keys leave no
    /// room for a label and its digit. Every other layout never starts a flick.
    var flicksHere: Bool {
        if metrics.pad?.isDocked == true { return KeyboardFlicks.isEnabled }
        return KeyboardFlicks.onPhone && metrics.pad == nil && posture == .phone && orientation == .portrait
    }

    /// Whether this layout draws the experiment's row: joined Dvorak letters in any text,
    /// search, URL or email field, or split Dvorak letters in a plain text field (the split
    /// keyboard keeps a URL, email or web search field's `.` beside space). Only then is its
    /// row 1 a key plane Adaptive touch learns.
    var hasDvorakPunctuationRow: Bool {
        dvorakPunctuation && !isNumberPad && layer == .letters && letters == .dvorak && (!isSplit || field == .text)
    }

    /// Settings › Keyboard › Number row's band is above row 1 (`KeyboardMetrics.numberRowHeight`);
    /// it holds 1 to 0, or symbols on the 123 page (`numberRowKeys`).
    var hasNumberRow: Bool { metrics.numberRowHeight > 0 }

    /// The Hex key sits at the strip's leading (left) end, so what grows from it or points at
    /// it (the recording bar's ✕ and ✓, its menu, the Full Access hint's Open Hex) mirrors.
    var hexOnLeading: Bool { hexPlacement == .stripLeading }

    static func height(
        for orientation: KeyboardOrientation,
        posture: KeyboardPosture = .phone,
        phoneSize: KeyboardPhoneSize = .regular,
        pad: KeyboardPadPlacement? = nil,
        numberRow: Bool = false,
        joinsUnfoldedKeyboard: Bool = false,
        showsBar: Bool = true
    ) -> CGFloat {
        KeyboardMetrics.for(
            orientation, posture: posture, phoneSize: phoneSize, pad: pad, numberRow: numberRow,
            joinsUnfoldedKeyboard: joinsUnfoldedKeyboard, showsBar: showsBar
        ).totalHeight
    }

    var totalHeight: CGFloat { metrics.totalHeight }

    /// Apple's predictive bar here: the strip with the Hex key's room (`stripFrame` leaves it out).
    var stripBarFrame: CGRect {
        var full = CGRect(x: horizontalInset, y: metrics.stripTop, width: width - 2 * horizontalInset, height: metrics.stripHeight)
        if let split {
            if hexOnLeading {
                // Over the left half with the Hex key, for the left thumb, mirroring the right.
                let maxX = split.leftEdge + SplitGeometry.stripLead
                full = CGRect(x: full.minX, y: full.minY, width: maxX - full.minX, height: full.height)
            } else {
                // Over the right half, where Apple's split keyboard puts its predictions.
                let minX = split.rightEdge - SplitGeometry.stripLead
                full = CGRect(x: minX, y: full.minY, width: full.maxX - minX, height: full.height)
            }
        }
        return full
    }

    /// Where the suggestion / undo strip sits.
    var stripFrame: CGRect {
        if !metrics.showsBar { return noticeCardFrame }
        let full = stripBarFrame
        guard let hex = key(.hex), hex.row < 0 else { return full }
        let reserved = metrics.appleBar ? KeyboardMetrics.appleIconCellWidth : hex.frame.width + metrics.side + metrics.gap
        return hexOnLeading
            ? CGRect(x: full.minX + reserved, y: full.minY, width: full.width - reserved, height: full.height)
            : CGRect(x: full.minX, y: full.minY, width: full.width - reserved, height: full.height)
    }

    /// Where a field with no bar shows a notice: over row 1's keys, a gap wider all round, so the
    /// keyboard keeps its height. The number pad's three keys on the Duo folded and turned are too
    /// narrow for a notice's words, so there it is as wide as the letter keys' row.
    var noticeCardFrame: CGRect {
        var row = keys.filter { $0.row == 0 }.reduce(CGRect.null) { $0.union($1.frame) }
        guard !row.isNull else { return .zero }
        if isTurnedCoverNumberPad {
            row.origin.x = liveColumn.lowerBound
            row.size.width = liveColumn.upperBound - liveColumn.lowerBound
        }
        let spread = min(4, metrics.rowGap / 2, metrics.stripBottom / 2)
        return row.insetBy(dx: 0, dy: -spread)
    }

    /// Where a dictation is: ✕ at the left of the bottom row, the dots, and a wide ✓ at its right
    /// end. On an iPhone ✓ is over the Hex key and return, so the same spot starts and finishes; on
    /// its number pad, whose Hex key is in the left corner, ✓ takes that corner and ✕ delete's. A
    /// docked iPad looks as an iPhone does, not with ✓ on its Hex key left of the space bar (Eli,
    /// 2026-12-27): ✓ is over the hide-keyboard key and the one before it. nil on a floating iPad
    /// keyboard, which dictates in its bar.
    struct RecordingRow: Equatable, Sendable {
        /// The bottom row's band, across the keyboard to its bottom.
        let band: CGRect
        let cancel: CGRect
        let dots: CGRect
        let done: CGRect
    }

    var recordingRow: RecordingRow? {
        guard let hex = key(.hex), hex.row == 3 else { return nil }
        let row = keys.filter { $0.row == 3 }
        let top = hex.frame.minY - metrics.rowGap / 2
        let band = CGRect(x: 0, y: top, width: width, height: totalHeight - top)
        let space = metrics.gap * 2
        if isNumberPad {
            guard let delete = key(.delete), let zero = key(.character("0")) else { return nil }
            let corner = row.filter { $0.frame.maxX <= zero.frame.minX }.reduce(hex.frame) { $0.union($1.frame) }
            return RecordingRow(band: band, cancel: delete.frame, dots: zero.frame, done: corner)
        }
        guard let first = row.map(\.frame).min(by: { $0.minX < $1.minX }) else { return nil }
        let done: CGRect
        if let hide = key(.dismiss)?.frame {
            done = hide.union(hide.offsetBy(dx: -hide.width - metrics.gap, dy: 0))
        } else if let end = key(.returnKey)?.frame {
            done = hex.frame.union(end)
        } else {
            return nil
        }
        let cancel = CGRect(x: first.minX, y: hex.frame.minY, width: hex.frame.width * 1.2, height: hex.frame.height)
        let dots = CGRect(x: cancel.maxX + space, y: hex.frame.minY, width: max(24, done.minX - cancel.maxX - 2 * space), height: hex.frame.height)
        return RecordingRow(band: band, cancel: cancel, dots: dots, done: done)
    }

    /// Where the Full Access hint goes: its two lines and chip keep the strip's band, and on a
    /// split keyboard the empty band over the other half too, so both of its lines read whole
    /// rather than in one half. Its Open Hex chip stays at the strip's end, beside the Hex key,
    /// so the band grows away from the key.
    var stripHintBand: CGRect {
        guard isSplit else { return stripFrame }
        return hexOnLeading
            ? CGRect(x: stripFrame.minX, y: stripFrame.minY, width: width - horizontalInset - stripFrame.minX, height: stripFrame.height)
            : CGRect(x: horizontalInset, y: stripFrame.minY, width: stripFrame.maxX - horizontalInset, height: stripFrame.height)
    }

    /// The column a live dictation reads in (the recording bar's well, ✕ and ✓, and the words
    /// under them), across the keyboard: the keys' own edges, and on a split keyboard a centred
    /// column no wider than `liveColumnWidth`, so the panel reads as one unit instead of
    /// reaching both halves' edges.
    static let liveColumnWidth: CGFloat = 600
    var liveColumn: ClosedRange<CGFloat> {
        let content = max(0, width - 2 * horizontalInset - metrics.side - metrics.trailing)
        let column = isSplit ? min(content, Self.liveColumnWidth) : content
        let minX = horizontalInset + metrics.side + (content - column) / 2
        return minX...(minX + column)
    }

    /// The three suggestion slots, in keyboard coordinates: thirds of the bar, as Apple's are
    /// (its dividers sit at a third and two thirds of the keyboard), with the Hex key's room
    /// taken from the slot beside it. In Apple's bar, thirds of what the Hex key's cell leaves,
    /// as Apple's three cells share what its icon's cell leaves.
    /// With the tools' arrow, thirds of what it and the Hex key leave.
    var stripSlotFrames: [CGRect] {
        var strip = stripFrame
        if stripToolsWidth > 0 {
            strip.size.width = max(0, strip.width - stripToolsWidth)
            if !hexOnLeading { strip.origin.x += stripToolsWidth }
        }
        let bar = metrics.appleBar || stripToolsWidth > 0 ? strip : stripBarFrame
        let third = bar.width / 3
        return (0..<3).map { index in
            let minX = max(strip.minX, bar.minX + CGFloat(index) * third)
            let maxX = min(strip.maxX, bar.minX + CGFloat(index + 1) * third)
            return CGRect(x: minX, y: strip.minY, width: max(0, maxX - minX), height: strip.height)
        }
    }

    var keysAreaFrame: CGRect {
        CGRect(x: 0, y: metrics.stripArea, width: width, height: metrics.keysArea)
    }

    /// Where the strip sits right on the keys (the Duo), its bottom points, below its pills and
    /// chips, belong to row 1's keys: a tap just above a keycap types it rather than picking a
    /// suggestion.
    static let stripTouchBand: CGFloat = 4

    /// How far above its keycaps row 1 takes touches: the gap under the strip, as Apple's keys
    /// reach about 8 pt above their keycaps to the predictive bar, or `stripTouchBand`.
    var rowOneReach: CGFloat { max(metrics.stripBottom, Self.stripTouchBand) }

    /// Where touches go to the keys: the key area plus `rowOneReach`. Hit frames tile it.
    var touchAreaFrame: CGRect {
        CGRect(x: 0, y: metrics.stripArea - rowOneReach, width: width, height: metrics.keysArea + rowOneReach)
    }

    /// A letter key's width on a 10-key row. Shift, delete and the bottom row are sized
    /// from it in every language, as Apple's are.
    var letterWidth: CGFloat {
        if isSplit { return SplitGeometry.keyWidth }
        if let padLetterWidth { return padLetterWidth }
        return Self.letterWidth(innerWidth: width - 2 * horizontalInset, metrics: metrics)
    }

    /// `x` as it would be with the halves pushed together, so a tap on the right half's G and
    /// one on the left half's land on the same key for Spatial autocorrect.
    func unsplitX(_ x: CGFloat) -> CGFloat {
        guard let split, x >= split.middle else { return x }
        return x - split.shift
    }

    /// The width of this page's character keys: `letterWidth`, or narrower where a row
    /// holds 11 keys (Norwegian letters).
    var characterWidth: CGFloat {
        if isSplit { return SplitGeometry.keyWidth }
        if let padLetterWidth { return padLetterWidth }
        if layer == .letters, letters == .dvorak {
            return Self.dvorakLetterWidth(innerWidth: width - 2 * horizontalInset, metrics: metrics)
        }
        return Self.letterWidth(
            innerWidth: width - 2 * horizontalInset,
            metrics: metrics,
            columns: Self.columns(Self.characterRows(for: layer, language: language, letters: letters))
        )
    }

    /// Apple's docked iPad keyboard shows no balloons; floating, it does, as an iPhone's.
    var showsBalloons: Bool { orientation == .portrait && metrics.pad?.isDocked != true }

    func key(_ kind: KeyKind) -> KeyboardKey? {
        keys.first { $0.kind == kind }
    }

    func hitTest(_ point: CGPoint) -> KeyboardKey? {
        keys.first { $0.takes(point) }
    }

    /// The balloon for a character key, kept inside the keyboard's bounds. `nil` for keys
    /// without one (space, modifiers) and in landscape, where there is no room above row 1.
    func balloon(for key: KeyboardKey) -> KeyBalloon? {
        guard showsBalloons, key.character != nil else { return nil }
        let isPhone = metrics.pad == nil
        let neck = isPhone ? KeyBalloon.phoneNeck : KeyBalloon.neck
        let fullHeight = isPhone ? KeyBalloon.phoneBubbleHeight(posture) : KeyBalloon.bubbleHeight
        let bubbleWidth = key.frame.width + (isPhone ? KeyBalloon.phoneExtraWidth : KeyBalloon.extraWidth)
        let room = key.frame.minY - neck
        let bubbleHeight = room >= fullHeight ? fullHeight : max(KeyBalloon.minimumBubbleHeight, room)
        let bubbleY = max(0, key.frame.minY - neck - bubbleHeight)
        // An edge key's bubble is pushed in just far enough to stay on screen, as Apple's is.
        let minX = max(0, horizontalInset)
        let maxX = max(minX, width - horizontalInset - bubbleWidth)
        var x = key.frame.midX - bubbleWidth / 2
        x = max(minX, min(maxX, x))
        let bubble = CGRect(
            x: x,
            y: bubbleY,
            width: bubbleWidth,
            height: bubbleHeight
        )
        return KeyBalloon(keyFrame: key.frame, bubble: bubble)
    }

    // MARK: - Building

    static func letterWidth(innerWidth: CGFloat, metrics: KeyboardMetrics, columns: Int = 10) -> CGFloat {
        (innerWidth - metrics.side - metrics.trailing - CGFloat(columns - 1) * metrics.gap) / CGFloat(columns)
    }

    /// Dvorak's letter keys: narrower than a 10-key row's, so shift and nine letters fill row 3
    /// edge to edge, as on Apple's (iOS 27.0 simulator: a 38.3 pt pitch where QWERTY's is 39.5 pt
    /// on a 402 pt iPhone).
    static func dvorakLetterWidth(innerWidth: CGFloat, metrics: KeyboardMetrics) -> CGFloat {
        let modifier = modifierWidth(letterWidth: letterWidth(innerWidth: innerWidth, metrics: metrics), gap: metrics.gap, metrics: metrics)
        return (innerWidth - metrics.side - metrics.trailing - modifier) / 9 - metrics.gap
    }

    /// Keys across the widest of rows 1 and 2, never fewer than 10.
    static func columns(_ rows: [[String]]) -> Int {
        max(10, rows.prefix(2).map(\.count).max() ?? 10)
    }

    /// `noComma: true` is Settings › Labs › No comma key: the punctuation row keeps its head, the
    /// period, and loses its comma, the four keys left spreading over the row's width.
    static func characterRows(
        for layer: KeyboardLayer,
        language: KeyboardLanguage = .english,
        letters: KeyboardLetterLayout? = nil,
        noComma: Bool = false
    ) -> [[String]] {
        // Greek's pages, as the system Greek keyboard shows them: ; is its question mark, so it
        // takes ?'s key on both, the ano teleia · takes ;'s key on 123, and ? takes |'s on #+=.
        let greek = language == .greek
        // Ukrainian's apostrophe key on both pages is ʼ (U+02BC), as on the system Ukrainian
        // keyboard (iOS 26.2 to 27.2 simulators), holding ʼ's options (`letterHolds`).
        let punctuation = (noComma
            ? [".", greek ? ";" : "?", "!", language == .ukrainian ? "\u{02BC}" : "'"]
            : [".", ",", greek ? ";" : "?", "!", language == .ukrainian ? "\u{02BC}" : "'"])
        switch layer {
        case .letters:
            return language.letterRows(language.offered(letters))
        case .numbers:
            return [
                "1234567890".map(String.init),
                ["-", "/", ":", greek ? "·" : ";", "(", ")", "$", "&", "@", "\""],
                punctuation,
            ]
        case .symbols:
            return [
                ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="],
                ["_", "\\", greek ? "?" : "|", "~", "<", ">", "€", "£", "¥", "•"],
                punctuation,
            ]
        }
    }

    /// `dvorakPunctuation` is the experiment of that name: comma
    /// and period on row 1 and a semicolon by the space bar. `commaPeriodKeys` is the other
    /// experiment's, already narrowed to the letters page in a text field on an iPhone.
    private static func buildKeys(
        width: CGFloat,
        metrics m: KeyboardMetrics,
        layer: KeyboardLayer,
        field: KeyboardFieldKind,
        showsGlobe: Bool,
        showsEmoji: Bool,
        inset: CGFloat,
        language: KeyboardLanguage,
        letters: KeyboardLetterLayout,
        hexPlacement placement: HexKeyPlacement,
        posture: KeyboardPosture,
        dvorakPunctuation: Bool,
        commaPeriodKeys: Bool,
        noCommaKey: Bool = false
    ) -> [KeyboardKey] {
        let innerWidth = width - 2 * inset
        let rows = characterRows(for: layer, language: language, letters: letters, noComma: noCommaKey)
        let dvorak = layer == .letters && letters == .dvorak
        // Settings › Labs › Dvorak punctuation: on the joined keyboard, row 1 keeps `,` and `.`
        // across plain text, web search, URL and email fields so `.` never jumps between row 1
        // and space, while URL keeps `/` and email keeps `@` beside space.
        let punctuation = dvorak && dvorakPunctuation
        let punctuationRow = punctuation
        // Modifiers and the bottom row keep the 10-key sizes; an 11-key layout narrows only
        // its character keys, and row 3's letters sit centred between shift and delete.
        let referenceW = letterWidth(innerWidth: innerWidth, metrics: m)
        let lw = dvorak
            ? dvorakLetterWidth(innerWidth: innerWidth, metrics: m)
            : letterWidth(innerWidth: innerWidth, metrics: m, columns: columns(rows))
        let modW = modifierWidth(letterWidth: referenceW, gap: m.gap, metrics: m)
        let left = inset + m.side
        let right = width - inset - m.trailing

        func rowY(_ row: Int) -> CGFloat {
            if row == numberRowIndex { return m.stripArea + m.keysTop }
            return m.stripArea + m.keysTop + m.numberRowPitch + CGFloat(row) * (m.keyHeight + m.rowGap)
        }

        var drawn: [(kind: KeyKind, row: Int, frame: CGRect, label: String, shifted: String?)] = []

        func add(_ kind: KeyKind, row: Int, x: CGFloat, w: CGFloat, label: String, shifted: String? = nil) {
            let h = row == 3 ? m.bottomRowHeight : row == numberRowIndex ? m.numberRowHeight : m.keyHeight
            drawn.append((kind, row, CGRect(x: x, y: rowY(row), width: w, height: h), label, shifted))
        }

        func addCharacters(_ chars: [String], row: Int, startX: CGFloat, keyWidth: CGFloat) {
            var x = startX
            for ch in chars {
                add(.character(ch), row: row, x: x, w: keyWidth, label: ch)
                x += keyWidth + m.gap
            }
        }

        func centredStart(count: Int, keyWidth: CGFloat) -> CGFloat {
            let total = CGFloat(count) * keyWidth + CGFloat(count - 1) * m.gap
            return left + (right - left - total) / 2
        }

        if dvorak {
            // Apple's Dvorak: row 1's seven letters end at a delete key a pitch and a half wide,
            // row 2's ten start at the edge, and row 3 is shift and nine letters, edge to edge.
            let pitch = lw + m.gap
            let deleteW = 1.5 * pitch - m.gap
            add(.delete, row: 0, x: right - deleteW, w: deleteW, label: "delete")
            if punctuationRow {
                // With the experiment, comma and period come before P on a pitch narrowed so the
                // nine keys start at the left margin and end where row 1's letters ended.
                let count = rows[0].count + 2
                let rowWidth = min(lw, (right - deleteW - m.gap - left - CGFloat(count - 1) * m.gap) / CGFloat(count))
                add(.character(","), row: 0, x: left, w: rowWidth, label: ",", shifted: "<")
                add(.character("."), row: 0, x: left + rowWidth + m.gap, w: rowWidth, label: ".", shifted: ">")
                addCharacters(rows[0], row: 0, startX: left + 2 * (rowWidth + m.gap), keyWidth: rowWidth)
            } else {
                addCharacters(rows[0], row: 0, startX: right - deleteW - CGFloat(rows[0].count) * pitch, keyWidth: lw)
            }
            addCharacters(rows[1], row: 1, startX: left, keyWidth: lw)
            add(.shift, row: 2, x: left, w: modW, label: "shift")
            addCharacters(rows[2], row: 2, startX: left + modW + m.gap, keyWidth: lw)
        }

        // The number row on the 123 page's digit columns, whatever the letters.
        let numberRow = drawsNumberRow(m)
        if numberRow {
            addCharacters(numberRowKeys(for: layer, language: language), row: numberRowIndex, startX: centredStart(count: 10, keyWidth: referenceW), keyWidth: referenceW)
        }

        // Rows 1 and 2.
        for row in 0..<2 where !dvorak {
            let chars = rows[row]
            addCharacters(chars, row: row, startX: centredStart(count: chars.count, keyWidth: lw), keyWidth: lw)
        }

        // Row 3: shift (or the symbol-page switch), the middle keys, delete. A letter row too
        // long for full-size shift and delete (Russian's nine) narrows them to fit instead, as
        // Apple's Russian keyboard does; every other layout keeps them at `modW`.
        let middle = rows[2]
        let row3ModW = layer == .letters
            ? min(modW, (right - left - CGFloat(middle.count) * lw - CGFloat(middle.count + 1) * m.gap) / 2)
            : modW
        if !dvorak {
            switch layer {
            case .letters:
                add(.shift, row: 2, x: left, w: row3ModW, label: "shift")
            case .numbers:
                add(.layerSwitch(.symbols), row: 2, x: left, w: modW, label: "#+=")
            case .symbols:
                add(.layerSwitch(.numbers), row: 2, x: left, w: modW, label: "123")
            }
            if layer == .letters {
                addCharacters(middle, row: 2, startX: centredStart(count: middle.count, keyWidth: lw), keyWidth: lw)
            } else {
                // Apple's punctuation row: five wide keys aligned to the s..k columns between modifiers.
                let edgeGap = 1.5 * (lw + m.gap) - modW
                let count = CGFloat(middle.count)
                let middleW = (right - left - 2 * modW - 2 * edgeGap - (count - 1) * m.gap) / count
                addCharacters(middle, row: 2, startX: left + modW + edgeGap, keyWidth: middleW)
            }
            add(.delete, row: 2, x: right - row3ModW, w: row3ModW, label: "delete")
        }

        // Row 4: 123/ABC, globe?, emoji?, space, field extras (@ . / . /), Hex, return.
        // With Dvorak punctuation on row 1, web search needs no `.` beside space and takes the
        // plain text bottom row; URL and email keep `/` and `@` without a second `.`.
        let layoutField: KeyboardFieldKind = field.isNumberPad || (punctuation && field == .webSearch) ? .text : field
        // On a 40 pt-tall row the emoji key takes only the middle of its keycap, as Apple's does;
        // the Duo unfolded and turned keeps its emoji key's whole keycap.
        let emojiTakesTheMiddle = m.keyHeight >= 40 && posture != .unfoldedWide
        let isCompactBottomRow = showsGlobe || showsEmoji || layoutField != .text
        // Docked on an iPad, the email and web rows' function keys are one letter wide, as Apple's
        // are there, so the hide-keyboard key fits beside them.
        let functionW = m.pad?.isDocked == true ? referenceW : modW
        let switchW = isCompactBottomRow ? functionW : referenceW * bottomSwitchWidthRatio
        let returnW = isCompactBottomRow ? (referenceW * compactReturnWidthRatio) : (referenceW * returnWidthRatio + m.gap)
        var leading: [(KeyKind, CGFloat, String)] = field.isNumberPad ? [] : [
            layer == .letters
                ? (.layerSwitch(.numbers), switchW, "123")
                : (.layerSwitch(.letters), switchW, language.lettersKeyLabel),
        ]
        if showsGlobe {
            leading.append((.globe, functionW, "globe"))
        }
        if showsEmoji, !field.isNumberPad {
            leading.append((.emoji, functionW, "emoji"))
        }
        if placement == .leftOfSpace {
            leading.append((.hex, functionW, "hex"))
        }
        var trailing = layoutField.keysRightOfSpace(width: referenceW, includingPeriod: !punctuation)
        if placement == .rightOfSpace {
            trailing.append((.hex, modW, "hex"))
        }
        trailing.append((.returnKey, returnW, "return"))
        if m.pad?.isDocked == true {
            trailing.append((.dismiss, referenceW, "dismiss"))
        }

        if m.pad == nil {
            for key in phoneBottomRow(
                metrics: m, left: left, right: right, letterWidth: referenceW, modifierWidth: modW, field: layoutField,
                includingPeriod: !punctuation, pageKey: (leading[0].0, leading[0].2), showsGlobe: showsGlobe, showsEmoji: showsEmoji
            ) {
                add(key.kind, row: 3, x: key.x, w: key.width, label: key.label)
            }
        } else if layoutField == .text || layoutField == .webSearch {
            // Floating on an iPad, Apple's iPhone row.
            // Apple's portrait bottom row stands on row 3's letter columns: 123 (and emoji, or
            // the globe on a Home-button iPhone) share the width from the edge to z's right edge,
            // the space bar runs from x to n, and return from m to the edge. With no emoji key
            // (Emoji not among the keyboards), Apple's 123 takes the whole first block. Hex's Hex
            // key, left or right of space, comes out of the space bar. In a web search field
            // Apple's return is 1.75 keys' pitch wide and a `.` one pitch wide stands before it
            // (iPhone 17 Pro, iOS 26.5 and 27.2), so the space bar ends a quarter pitch sooner.
            let pitch = referenceW + m.gap
            let blockEnd = left + 2.5 * pitch - m.gap
            let returnStart = left + (layoutField == .webSearch ? 8.25 : 7.5) * pitch
            // Docked on an iPad, Apple's hide-keyboard key ends the row: one letter wide, after return.
            let dismissW = m.pad?.isDocked == true ? referenceW : 0
            let returnEnd = dismissW > 0 ? right - dismissW - m.gap : right
            var block: [(KeyKind, String)] = field.isNumberPad ? [] : [(leading[0].0, leading[0].2)]
            if showsGlobe { block.append((.globe, "globe")) }
            // Beside the globe, the emoji key takes x's column, where Apple's dictation key is.
            let emojiInColumn = showsEmoji && !field.isNumberPad && showsGlobe
            if showsEmoji, !field.isNumberPad, !emojiInColumn { block.append((.emoji, "emoji")) }
            var x = left
            if !block.isEmpty {
                let blockW = (blockEnd - left - CGFloat(block.count - 1) * m.gap) / CGFloat(block.count)
                for (kind, label) in block {
                    add(kind, row: 3, x: x, w: blockW, label: label)
                    x += blockW + m.gap
                }
            }
            if emojiInColumn {
                add(.emoji, row: 3, x: x, w: referenceW, label: "emoji")
                x += referenceW + m.gap
            }
            var spaceEnd = returnStart - m.gap
            if layoutField == .webSearch {
                spaceEnd -= pitch
                add(.character("."), row: 3, x: spaceEnd + m.gap, w: referenceW, label: ".")
            }
            if placement == .leftOfSpace {
                add(.hex, row: 3, x: x, w: modW, label: "hex")
                x += modW + m.gap
            }
            if placement == .rightOfSpace {
                add(.hex, row: 3, x: spaceEnd - modW, w: modW, label: "hex")
                spaceEnd -= modW + m.gap
            }
            add(.space, row: 3, x: x, w: max(lw, spaceEnd - x), label: "space")
            add(.returnKey, row: 3, x: returnStart, w: returnEnd - returnStart, label: "return")
            if dismissW > 0 {
                add(.dismiss, row: 3, x: right - dismissW, w: dismissW, label: "dismiss")
            }
        } else {
            let fixed = (leading + trailing).reduce(0) { $0 + $1.1 }
            let itemCount = CGFloat(leading.count + trailing.count + 1)
            let spaceW = max(lw, (right - left) - fixed - (itemCount - 1) * m.gap)
            var x = left
            for (kind, w, label) in leading {
                add(kind, row: 3, x: x, w: w, label: label)
                x += w + m.gap
            }
            add(.space, row: 3, x: x, w: spaceW, label: "space")
            x += spaceW + m.gap
            for (kind, w, label) in trailing {
                add(kind, row: 3, x: x, w: w, label: label)
                x += w + m.gap
            }
        }

        // Settings › Labs › Dvorak punctuation: a semicolon just left of the space bar,
        // taking its width from it, where the bar holds a letter-wide key and a space besides.
        if punctuation, let i = drawn.firstIndex(where: { $0.kind == .space && $0.row == 3 }) {
            let space = drawn[i].frame
            if space.width >= 2 * referenceW + m.gap {
                drawn[i] = (
                    .space, 3,
                    CGRect(x: space.minX + referenceW + m.gap, y: space.minY, width: space.width - referenceW - m.gap, height: space.height),
                    "space", nil
                )
                drawn.append((.character(";"), 3, CGRect(x: space.minX, y: space.minY, width: referenceW, height: space.height), ";", ":"))
            }
        }

        // Settings › Labs › Comma and period keys: a comma just left of the space bar and
        // a period just right of it, taking their width from it, where the bar still holds a
        // letter-wide key and a space besides both.
        if commaPeriodKeys {
            Self.addCommaPeriodKeys(to: &drawn, keyWidth: referenceW, gap: m.gap, comma: !noCommaKey)
        }

        // Touch targets: split every gap down the middle; outer keys reach the edges, and row 1
        // the gap under the strip (or the strip's bottom band).
        let top = m.stripArea - max(m.stripBottom, stripTouchBand)
        let bottom = m.totalHeight
        var keys: [KeyboardKey] = []
        // The gap above the space bar is the space bar's, as Apple's (iOS 27.2) is: row 3's keys over it
        // end at their keycaps. Elsewhere gaps split, so a low m over return stays m (Ryan's taps).
        let spaceKeycap = m.pad == nil ? drawn.first { $0.kind == .space && $0.row == 3 }?.frame : nil
        var spaceBand: (CGFloat, CGFloat)?
        for row in (numberRow ? [numberRowIndex] : []) + Array(0..<4) {
            let rowKeys = drawn.filter { $0.row == row }.sorted { $0.frame.minX < $1.frame.minX }
            let y0 = row == numberRowIndex || (row == 0 && !numberRow) ? top : rowY(row) - m.rowGap / 2
            let y1 = row == 3 ? bottom : rowY(row == numberRowIndex ? 0 : row + 1) - m.rowGap / 2
            for (i, item) in rowKeys.enumerated() {
                let x0 = i == 0 ? 0 : (rowKeys[i - 1].frame.maxX + item.frame.minX) / 2
                let x1 = i == rowKeys.count - 1 ? width : (item.frame.maxX + rowKeys[i + 1].frame.minX) / 2
                var hit = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
                if row == 3, item.kind == .space, i > 0, rowKeys[i - 1].kind == .emoji {
                    // Apple's emoji key takes only the middle of its keycap, leaving a 9 pt strip
                    // beside the space bar that types nothing. Space takes half of it, keeping a
                    // 4.5 pt dead buffer beside emoji so a thumb aimed at it doesn't type space.
                    let emojiHitMaxX = rowKeys[i - 1].frame.maxX - 6
                    if emojiTakesTheMiddle, hit.minX - emojiHitMaxX > 4.5 {
                        hit.origin.x -= 4.5
                        hit.size.width += 4.5
                    }
                }
                if row == 2, let space = spaceKeycap, item.frame.midX > space.minX, item.frame.midX < space.maxX {
                    hit.size.height = item.frame.maxY - y0
                    spaceBand = (min(spaceBand?.0 ?? x0, x0), max(spaceBand?.1 ?? x1, x1))
                }
                if item.kind == .emoji, row == 3, emojiTakesTheMiddle {
                    // Apple's emoji key takes taps only well inside its keycap, 6 pt in from each
                    // side and 7.5 pt below its top, and the margins around it type nothing:
                    // a finger aimed at 123 or space that lands near it doesn't switch keyboards.
                    hit = CGRect(x: item.frame.minX + 6, y: item.frame.minY + 7.5, width: item.frame.width - 12, height: y1 - item.frame.minY - 7.5)
                }
                var key = KeyboardKey(kind: item.kind, row: row, frame: item.frame, hitFrame: hit, label: item.label, shifted: item.shifted)
                if item.kind == .space, row == 3, let band = spaceBand {
                    key.gapHitFrame = CGRect(x: band.0, y: rowY(3) - m.rowGap, width: band.1 - band.0, height: m.rowGap / 2)
                }
                keys.append(key)
            }
        }
        if placement.isInStrip {
            keys.append(stripHexKey(width: width, metrics: m, inset: inset, placement: placement))
        }
        return keys
    }
}

/// Where a split keyboard's halves end. Apple's split keyboard on the Duo unfolded upright
/// (iOS 27.2 simulator, 801 pt keyboard): 46.3 pt keycaps on a 57 pt pitch, shift and delete
/// 63.3 pt, 123 66.7 pt, globe and emoji 40.7 pt, return 66 pt; each half starts at the
/// keyboard's side, the middle (about 220 pt) holds no key, and its predictions sit over the
/// right half.
nonisolated struct SplitGeometry: Equatable, Sendable {
    static let keyWidth: CGFloat = 46.3
    static let gap: CGFloat = 10.7
    static var pitch: CGFloat { keyWidth + gap }
    static let modifierWidth: CGFloat = 63.3
    static let layerSwitchWidth: CGFloat = 66.7
    static let smallKeyWidth: CGFloat = 40.7
    static let returnWidth: CGFloat = 66
    /// How far left of the right half's first key the strip starts (Apple's first prediction).
    static let stripLead: CGFloat = 38.3

    /// The left half's right edge (row 1's last keycap) and the right half's left edge.
    let leftEdge: CGFloat
    let rightEdge: CGFloat

    /// Touches right of this belong to the right half.
    var middle: CGFloat { (leftEdge + rightEdge) / 2 }
    /// How far the right half would move left to sit one gap after the left half.
    var shift: CGFloat { rightEdge - leftEdge - Self.gap }

    /// One row's keys for each half: an even row splits down the middle, an odd one gives its
    /// middle key to both halves, as Apple's English split keeps G and V on both sides.
    static func halves(_ row: [String]) -> (left: [String], right: [String]) {
        let n = row.count
        guard n > 1 else { return (row, row) }
        if n % 2 == 1 {
            return (Array(row[...(n / 2)]), Array(row[(n / 2)...]))
        }
        return (Array(row[..<(n / 2)]), Array(row[(n / 2)...]))
    }
}

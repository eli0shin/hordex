import CoreText
import UIKit

/// How Apple draws the labels and icons on an iPhone's keys, for each place its keyboard draws
/// them differently: an upright iPhone, a turned one, and the Duo closed and open, each upright
/// and turned.
/// An iPad's keys have none of this and keep `LabelStyle`'s own statics.
///
/// Apple's labels are set in a keycap font no other keyboard may load. It is San Francisco at its
/// smallest optical size, a little narrower and lighter, so San Francisco with those axes draws
/// the same shapes (`LabelStyle.Axes`). Every number was fitted to the pixels of Apple's keys
/// (iOS 27.3): the 18 Pro and Pro Max in the simulator, the Duo closed and open, each
/// way up, in Eli's screenshots of every page. Two lowercase pages are still the simulator's: the
/// closed Duo's turned, and the open Duo's turned, scaled as his phone's capitals are to its.
struct KeyboardKeyLook: Equatable {
    typealias LabelStyle = KeyboardKeyPlaneView.LabelStyle

    var lowercase: CGFloat
    /// Capitals', digits' and symbols' size.
    var capital: CGFloat
    /// . , ? ! and ’ on the 123 and #+= pages: larger than the other symbols on the Duo.
    var punctuation: CGFloat
    /// How much lower than a digit those stand.
    var punctuationDrop: CGFloat
    /// How far below the key's middle each row's labels stand, rows 1 to 3 (they differ on the
    /// open Duo).
    var lowercaseDrop: [CGFloat]
    var capitalDrop: [CGFloat]
    /// How much lower than `ownShapes` has them Apple stands some symbols here.
    var symbolDrops: [String: CGFloat] = [:]
    /// 123 and ABC on row 4.
    var numbersKey: LabelStyle
    var lettersKey: LabelStyle
    /// 123 on the #+= page's row 3, and #+= itself.
    var backKeyDrop: CGFloat
    var symbolsKeyDrop: CGFloat
    /// The icons' SF Symbols point size, regular weight; the Hex mark is as tall and as heavy.
    var icon: CGFloat
    var shiftDrop: CGFloat
    var deleteDrop: CGFloat
    /// Globe, emoji, the Hex mark and return.
    var bottomIconDrop: CGFloat
    /// The pop-up's letter; its digits and symbols are the key's, `popupSymbolScale` as large.
    var popupLetter: CGFloat

    static let phone = KeyboardKeyLook(
        lowercase: 24.25, capital: 21.78, punctuation: 21.78, punctuationDrop: 0,
        lowercaseDrop: [-0.67, -0.67, -0.67], capitalDrop: [0.17, 0.17, 0.17],
        numbersKey: .numbersKey(18, drop: -1.5, kern: 0.6), lettersKey: .lettersKey(18, drop: -1.33, kern: 0.4),
        backKeyDrop: -0.33, symbolsKeyDrop: 0,
        icon: 19, shiftDrop: 0.5, deleteDrop: 0.5, bottomIconDrop: -1.17, popupLetter: 37.1
    )
    static let turned = KeyboardKeyLook(
        lowercase: 21.38, capital: 18.94, punctuation: 18.94, punctuationDrop: 0.33,
        lowercaseDrop: [-0.67, -0.67, -0.67], capitalDrop: [0, 0, 0],
        numbersKey: .numbersKey(15.12, drop: -0.67, kern: 0.6), lettersKey: .lettersKey(18, drop: -1.67, kern: 0.4),
        backKeyDrop: -0.67, symbolsKeyDrop: -0.33,
        icon: 18, shiftDrop: -0.17, deleteDrop: -0.17, bottomIconDrop: -1.17, popupLetter: 37.1
    )
    static let duoClosed = KeyboardKeyLook(
        lowercase: 21.65, capital: 19.23, punctuation: 22.77, punctuationDrop: 0.95,
        lowercaseDrop: [-1.67, -1.67, -1.67], capitalDrop: [0, 0, 0],
        symbolDrops: ["/": 0.67, ":": 0.67, "#": 0.67, "_": 1, "\\": 0.33, "|": 0.33, "<": 0.33, ">": 0.33, "€": 0.33],
        numbersKey: .numbersKey(15.75, drop: -0.67, kern: 0.6, axes: .duoNumbersKey), lettersKey: .lettersKey(15.75, drop: -0.67, kern: 0.3),
        backKeyDrop: 0, symbolsKeyDrop: 1,
        icon: 20, shiftDrop: 0.33, deleteDrop: 0.5, bottomIconDrop: -0.17, popupLetter: 39.1
    )
    static let duoClosedTurned = KeyboardKeyLook(
        lowercase: 20.69, capital: 18.31, punctuation: 21.73, punctuationDrop: 0,
        lowercaseDrop: [-1.67, -2, -2], capitalDrop: [0.33, 0, 0.67],
        symbolDrops: ["/": 1, "\u{201D}": 0.6, "_": 1, "^": -0.4, "*": -0.33],
        numbersKey: .numbersKey(15, drop: -1, kern: 0.6), lettersKey: .lettersKey(15, drop: -1, kern: 0.4),
        backKeyDrop: -1, symbolsKeyDrop: 0.33,
        icon: 20, shiftDrop: -0.33, deleteDrop: -0.17, bottomIconDrop: 0, popupLetter: 39.1
    )
    static let duoOpen = KeyboardKeyLook(
        lowercase: 26.56, capital: 24, punctuation: 28.6, punctuationDrop: -0.2,
        lowercaseDrop: [-1.33, -2, -2], capitalDrop: [0.33, 0.67, 0.67],
        symbolDrops: [
            ".": 0.87, ",": 0.4, "?": -0.27, "!": -0.47, "\u{2019}": -0.87, "@": -0.33, "\u{201D}": -0.4, "\\": -0.5,
            "|": -0.5, "<": -0.47, ">": -0.47, "\u{2022}": -0.37, "*": 0.33, "+": -0.4,
        ],
        numbersKey: .numbersKey(19, drop: -1, kern: 0.1, axes: .duoNumbersKey), lettersKey: .lettersKey(19, drop: -1, kern: 0.3),
        backKeyDrop: -1, symbolsKeyDrop: -1,
        icon: 20, shiftDrop: -0.67, deleteDrop: -0.5, bottomIconDrop: -0.17, popupLetter: 39.1
    )
    static let duoOpenTurned = KeyboardKeyLook(
        lowercase: 27.4, capital: 24.73, punctuation: 29.24, punctuationDrop: 0.3,
        lowercaseDrop: [-1.33, -2.33, -2.33], capitalDrop: [0.33, 1, 0.33],
        symbolDrops: [
            ".": 0.37, "\u{2019}": -0.36, ":": -0.33, "@": -0.33, "\u{201D}": -0.4, "\\": -0.5, "|": -0.5, "~": -0.8,
            "£": -0.33, "\u{2022}": -0.7, "#": 0.43, "^": -0.4, "*": -0.33, "+": -0.4,
        ],
        numbersKey: .numbersKey(17.5, drop: -0.67, kern: 0.6), lettersKey: .lettersKey(17.5, drop: -0.67, kern: 0.6),
        backKeyDrop: -1, symbolsKeyDrop: 0.33,
        icon: 20, shiftDrop: 0.17, deleteDrop: 0.33, bottomIconDrop: 0, popupLetter: 41.1
    )

    /// nil on an iPad.
    @MainActor
    static func of(_ layout: KeyboardLayout) -> KeyboardKeyLook? {
        guard layout.metrics.pad == nil else { return nil }
        if layout.orientation == .landscape { return layout.posture == .cover ? duoClosedTurned : turned }
        return switch layout.posture {
        case .phone: phone
        case .cover: duoClosed
        case .unfoldedTall: duoOpen
        // Apple's split keys are an iPhone's in size, and nobody has measured their labels.
        case .unfoldedWide: layout.isSplit ? phone : duoOpenTurned
        }
    }

    /// A letter's style, on row 0, 1 or 2 (the number row, above them, is -1).
    func letter(capital isCapital: Bool, row: Int) -> LabelStyle {
        isCapital
            ? LabelStyle(size: capital, yOffset: Self.drop(capitalDrop, row), axes: .capital)
            : LabelStyle(size: lowercase, yOffset: Self.drop(lowercaseDrop, row), axes: .lowercase)
    }

    /// A digit's or symbol's.
    func symbol(_ label: String, row: Int) -> LabelStyle {
        let isPunctuation = Self.punctuationLabels.contains(label)
        let size = isPunctuation ? punctuation : capital
        var style = LabelStyle(
            size: size, yOffset: Self.drop(capitalDrop, row) + (isPunctuation ? punctuationDrop : 0), axes: .symbol,
            caseSensitive: Self.caseSensitiveLabels.contains(label)
        )
        if let own = Self.ownShapes[label] {
            style.size *= own.scale
            style.axes = own.axes
            style.yOffset += own.drop
            style.xOffset = own.shift
        }
        style.yOffset += symbolDrops[label] ?? 0
        return style
    }

    var backKey: LabelStyle { .numbersKey(15.12, drop: backKeyDrop, kern: 0.6) }
    var symbolsKey: LabelStyle { LabelStyle(size: 12.88, yOffset: symbolsKeyDrop, axes: .symbolsKey, kern: 0.2, caseSensitive: true) }

    /// The pop-up's label for a pressed key.
    func popup(_ label: String) -> LabelStyle {
        if label.first?.isLetter == true { return LabelStyle(size: popupLetter, yOffset: 0, axes: .popup) }
        var style = symbol(label, row: 0)
        style.yOffset = (style.yOffset - Self.drop(capitalDrop, 0)) * Self.popupSymbolScale + 0.33
        style.size *= Self.popupSymbolScale * Self.phone.capital / capital
        return style
    }

    private static let popupSymbolScale: CGFloat = 1.66

    private static func drop(_ rows: [CGFloat], _ row: Int) -> CGFloat {
        rows[min(max(row, 0), rows.count - 1)]
    }

    private static let punctuationLabels: Set<String> = [".", ",", "?", "!", "\u{2019}"]
    private static let caseSensitiveLabels: Set<String> = ["-", ":", "(", ")", "[", "]", "{", "}", "*", "=", "<", ">"]

    private struct OwnShape {
        let scale: CGFloat
        let drop: CGFloat
        let shift: CGFloat
        let axes: LabelStyle.Axes

        init(_ size: CGFloat, _ weight: CGFloat, _ width: CGFloat, drop: CGFloat, shift: CGFloat = 0) {
            scale = size / KeyboardKeyLook.phone.capital
            self.drop = drop
            self.shift = shift
            axes = LabelStyle.Axes(weight: weight, opticalSize: 18, width: width)
        }
    }

    /// Symbols Apple's keycap font draws in proportions of their own, as sizes on the iPhone.
    /// Its @, %, ~ and > are other shapes, which no size matches.
    private static let ownShapes: [String: OwnShape] = [
        "-": OwnShape(21.78, 436, 96, drop: -0.33),
        "/": OwnShape(19.75, 400, 150, drop: -2),
        ":": OwnShape(24.55, 375, 105, drop: 3),
        ";": OwnShape(20.44, 460, 116, drop: 0.2),
        "$": OwnShape(22.62, 430, 95, drop: 0.2),
        "&": OwnShape(21.44, 425, 101, drop: 0.2),
        "@": OwnShape(21.78, 436, 96, drop: -0.67),
        "\u{201D}": OwnShape(19.94, 470, 120, drop: -0.6),
        ".": OwnShape(21, 485, 125, drop: 1.33),
        ",": OwnShape(24.31, 382, 114, drop: -0.2),
        "?": OwnShape(22.06, 415, 97, drop: -0.2),
        "!": OwnShape(21.9, 400, 105, drop: 0.33),
        "\u{2019}": OwnShape(19.88, 445, 111, drop: -0.6),
        "[": OwnShape(21.78, 450, 97, drop: 0),
        "]": OwnShape(21.78, 450, 97, drop: 0),
        "#": OwnShape(25.38, 405, 101.5, drop: -0.1),
        "%": OwnShape(21.5, 430, 80, drop: -0.1),
        "^": OwnShape(23.68, 412, 49.5, drop: 0.75),
        "*": OwnShape(19.19, 440, 100, drop: 0),
        "+": OwnShape(21.78, 436, 96, drop: -1.6),
        "=": OwnShape(16.12, 512, 123, drop: -0.1),
        "_": OwnShape(21.11, 435, 93.5, drop: 1.7),
        "\\": OwnShape(19.8, 390, 150, drop: -1.5),
        "|": OwnShape(19.75, 410, 142, drop: -1.5),
        "~": OwnShape(22.05, 580, 86, drop: -1.2),
        "<": OwnShape(27.49, 420, 52, drop: -0.2, shift: 1),
        ">": OwnShape(31, 385, 51, drop: -0.2, shift: 0.5),
        "€": OwnShape(22.99, 400, 78, drop: -0.1),
        "£": OwnShape(22.88, 410, 76.5, drop: 0),
        "¥": OwnShape(21.68, 470, 89, drop: -0.2),
        "•": OwnShape(27, 610, 122, drop: -1.3),
    ]
}

/// How Apple draws the labels on a number pad's keys where they aren't its upright iPhone's: on the
/// Duo folded and turned, the digits as large as an upright iPhone's keys have them and the letters
/// close under them (iOS 27.3, the simulator, whose letter keys there are where Eli's phone has them).
struct KeyboardNumberPadLook: Equatable {
    typealias LabelStyle = KeyboardKeyPlaneView.LabelStyle

    /// How far from the key's middle each row's digits and letters stand.
    var digitDrop: [CGFloat]
    var lettersDrop: [CGFloat]
    /// Delete's SF Symbols point size, regular weight.
    var icon: CGFloat

    static let duoClosedTurned = KeyboardNumberPadLook(digitDrop: [-6.67, -6.33, -6.67, -5], lettersDrop: [9.33, 9.67, 9.33], icon: 23)

    /// nil where the pad is drawn as an upright or turned iPhone's.
    @MainActor
    static func of(_ layout: KeyboardLayout) -> KeyboardNumberPadLook? {
        layout.isTurnedCoverNumberPad ? duoClosedTurned : nil
    }

    func digit(row: Int) -> LabelStyle {
        LabelStyle(size: 21.78, yOffset: digitDrop[min(row, digitDrop.count - 1)], axes: .symbol)
    }

    func letters(row: Int) -> LabelStyle {
        LabelStyle(size: 10.4, yOffset: lettersDrop[min(row, lettersDrop.count - 1)], axes: .padLetters, kern: 2.1)
    }

    /// The decimal pad's `.` or `,`.
    var separator: LabelStyle { LabelStyle(size: 22, yOffset: -2.67) }
}

extension KeyboardKeyPlaneView.LabelStyle {
    /// San Francisco's own axes, for the shapes `UIFont.Weight` can't ask for: the system draws
    /// text at the optical size of its point size, and Apple's keycaps keep the smallest.
    ///
    /// Settings › Accessibility › Bold Text can't reach a font whose weight is set this way, so it
    /// draws at `boldWeight`: Apple's lowercase gains about 100 there and every other label about
    /// 215 (iOS 27.3, an 18 Pro).
    struct Axes: Hashable {
        let weight: CGFloat
        let opticalSize: CGFloat
        let width: CGFloat
        var boldGain: CGFloat = 215
        var boldWeight: CGFloat { weight + boldGain }

        static let lowercase = Axes(weight: 390, opticalSize: 17, width: 95.5, boldGain: 100)
        static let capital = Axes(weight: 446, opticalSize: 17, width: 91.5)
        static let symbol = Axes(weight: 436, opticalSize: 18, width: 96)
        static let numbersKey = Axes(weight: 430, opticalSize: 23, width: 97)
        static let duoNumbersKey = Axes(weight: 436, opticalSize: 21, width: 96)
        static let lettersKey = Axes(weight: 438, opticalSize: 19.8, width: 92.8)
        static let symbolsKey = Axes(weight: 475, opticalSize: 29, width: 105.5)
        static let popup = Axes(weight: 385, opticalSize: 19, width: 89.25, boldGain: 105)
        static let padLetters = Axes(weight: 585, opticalSize: 20, width: 93.8)
        static let spaceCode = Axes(weight: 450, opticalSize: 17, width: 45)

        func font(size: CGFloat, bold: Bool) -> UIFont {
            let variations = [Self.tag("wght"): bold ? boldWeight : weight, Self.tag("opsz"): opticalSize, Self.tag("wdth"): width]
            let key = UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)
            return UIFont(descriptor: UIFont.systemFont(ofSize: size).fontDescriptor.addingAttributes([key: variations]), size: size)
        }

        private static func tag(_ name: String) -> Int { name.utf8.reduce(0) { $0 << 8 | Int($1) } }
    }

    /// 123 and ABC, on the keys that change the page.
    static func numbersKey(_ size: CGFloat, drop: CGFloat, kern: CGFloat, axes: Axes = .numbersKey) -> Self {
        Self(size: size, yOffset: drop, axes: axes, kern: kern)
    }

    static func lettersKey(_ size: CGFloat, drop: CGFloat, kern: CGFloat) -> Self {
        Self(size: size, yOffset: drop, axes: .lettersKey, kern: kern)
    }

    /// The language's code in the space bar's corner ("EN").
    static let spaceCode = Self(size: 13.5, yOffset: 0, axes: .spaceCode)
}

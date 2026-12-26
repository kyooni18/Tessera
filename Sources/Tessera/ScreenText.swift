import TesseraTerminal

/// Fits text to screen rows, counting East Asian wide characters and default emoji presentation as two columns.
public enum ScreenText {
    /// `text` clipped to `width` columns. A clipped text ends with an ellipsis.
    public static func fit(_ text: String, _ width: Int) -> String {
        guard width > 0 else { return "" }
        guard columns(of: text) > width else { return text }
        return String(head(Substring(text), columns: width - 1)) + "…"
    }

    /// `text` split into rows of at most `width` columns. A word moves to the next row when it does not fit, and a word
    /// longer than a row is broken across rows. Each newline ends a row, and an empty paragraph keeps a blank row.
    /// A character wider than `width` occupies a row by itself.
    public static func wrap(_ text: String, width: Int) -> [String] {
        guard width > 0 else { return [] }
        var rows: [String] = []
        for paragraph in lines(of: text) {
            let firstRow = rows.count
            var row = ""
            for word in paragraph.split(separator: " ") {
                var rest = Substring(word)
                // A word longer than a whole row is cut into full rows. The last piece starts the row being built.
                while columns(of: rest) > width {
                    if !row.isEmpty {
                        rows.append(row)
                        row = ""
                    }
                    // A character wider than a whole row still takes a row of its own, so the loop always advances.
                    var piece = head(rest, columns: width)
                    if piece.isEmpty {
                        piece = rest.prefix(1)
                    }
                    rows.append(String(piece))
                    rest = rest.dropFirst(piece.count)
                }
                if row.isEmpty {
                    row = String(rest)
                } else if columns(of: row) + 1 + columns(of: rest) <= width {
                    row += " " + String(rest)
                } else {
                    rows.append(row)
                    row = String(rest)
                }
            }
            if !row.isEmpty || rows.count == firstRow {
                rows.append(row)
            }
        }
        return rows
    }

    /// The lines of `text`. A CR LF pair is one `Character`, so splitting at `\n` alone would miss it.
    static func lines<S: StringProtocol>(of text: S) -> [S.SubSequence] {
        text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" }
    }

    /// The width of `text` in terminal columns.
    public static func columns<S: Sequence>(of text: S) -> Int where S.Element == Character {
        text.reduce(0) { $0 + columns(of: $1) }
    }

    /// The columns a tab takes. A cell grid has no tab stops, so every tab is the same blank, as in a Markdown code block.
    static let tabColumns = 4

    /// The width of one character in terminal columns, as `ScreenCanvas` draws it. East Asian wide characters and emoji take
    /// two, including a text symbol that a variation selector turns into an emoji, and so do letters that a terminal sets side
    /// by side, such as an Indic consonant with a spacing vowel sign. `docs/terminal-widths.md` has what terminals say.
    /// A character with hidden parts, such as bidirectional controls or zero-width spaces, takes one more for the substitute
    /// that shows them. A tab takes four.
    public static func columns(of character: Character) -> Int {
        if let simple = simpleColumns(of: character) { return simple }
        let glyph = Glyph(character)
        return glyph.columns + (glyph.hidden == nil ? 0 : 1)
    }

    /// The width of a character that is drawn as it is, or `nil` when it needs a `Glyph`.
    static func simpleColumns(of character: Character) -> Int? {
        let utf8 = character.utf8
        if utf8.count == 1, let byte = utf8.first { return byte >= 0x20 && byte != 0x7F ? 1 : nil }
        let scalars = character.unicodeScalars
        guard let first = scalars.first, scalars.index(after: scalars.startIndex) == scalars.endIndex else { return nil }
        switch first.value {
        case 0xAC00...0xD7A3, 0x4E00...0x9FFF: return 2
        case 0x2500...0x259F: return 1
        default:
            if TextSafety.isControl(first) || TextSafety.isHidden(first) || TextSafety.isMark(first) || TextSafety.isTrailingJamo(first) {
                return nil
            }
            return columns(of: first)
        }
    }

    private static func columns(of scalar: Unicode.Scalar) -> Int {
        if scalar.value < 0x1100 { return 1 }
        if scalar.properties.isEmojiPresentation { return 2 }
        return wideRanges.contains { $0.contains(scalar.value) } ? 2 : 1
    }

    /// How one character is drawn, with the original text that copying gives back.
    struct Glyph {
        /// What its first cell shows, or empty when all of it is hidden.
        var text: String
        var columns: Int
        /// The original text when the cell shows something else.
        var source: String?
        /// The original text that a substitute in the next column stands for.
        var hidden: String?

        init(_ character: Character) {
            let original = String(character)
            text = original
            columns = 1
            if character == "\t" {
                text = " "
                columns = ScreenText.tabColumns
                source = original
                return
            }
            guard let first = character.unicodeScalars.first else { return }
            if TextSafety.isControl(first) {
                text = TextSafety.substitute
                source = original
                return
            }
            if let parts = TextSafety.parts(of: character.unicodeScalars) {
                let scalars = original.unicodeScalars
                let split = scalars.index(scalars.startIndex, offsetBy: parts.firstStray)
                hidden = String(scalars[split...])
                text = parts.drawn
                source = String(scalars[..<split])
            }
            guard !text.isEmpty else {
                columns = 0
                return
            }
            // What is drawn may start after the first scalar, such as a skin tone behind a hidden character.
            let base = text.unicodeScalars.first ?? first
            if TextSafety.isMark(base) || TextSafety.isTrailingJamo(base) {
                // A mark with no letter to sit on, or a vowel or final consonant with no syllable. Terminals give both no
                // column, and would add them to the cell before.
                source = source ?? original
                text = "\u{25CC}" + text
                columns = Self.columns(of: text.unicodeScalars, first: "\u{25CC}")
                return
            }
            columns = Self.columns(of: text.unicodeScalars, first: base)
        }

        /// The base decides, unless a selector, a skin tone or a joiner makes a text symbol an emoji. Unicode (UAX #11) asks
        /// for two columns there. Terminals differ, so the renderer places the cell after one. Other parts that are not marks
        /// take columns of their own, up to the two that a cell has: a terminal erases a wide character cut in half.
        private static func columns(of scalars: String.UnicodeScalarView, first: Unicode.Scalar) -> Int {
            let base = ScreenText.columns(of: first)
            guard base == 1 else { return base }
            let isEmoji = first.properties.isEmoji
            return scalars.dropFirst().contains { scalar in
                if isEmoji, scalar.value == 0xFE0F || scalar.value == 0x200D { return true }
                return !TextSafety.isMark(scalar) && !TextSafety.isHidden(scalar) && !TextSafety.isTrailingJamo(scalar)
            } ? 2 : 1
        }
    }

    /// The longest leading part of `text` that fits in `width` columns.
    public static func head(_ text: Substring, columns width: Int) -> Substring {
        var used = 0
        var end = text.startIndex
        for index in text.indices {
            used += columns(of: text[index])
            if used > width { break }
            end = text.index(after: index)
        }
        return text[..<end]
    }

    /// The code points that take two columns: wide and fullwidth in Unicode's EastAsianWidth, with the gaps between assigned
    /// ones filled. Emoji are decided by their default presentation, so a pictograph such as U+1F5A5 that is text by default
    /// takes one.
    private static let wideRanges: [ClosedRange<UInt32>] = [
        0x1100...0x115F, 0x2329...0x232A, 0x2630...0x2637, 0x268A...0x268F, 0x2E80...0x303E, 0x3041...0x3247,
        0x3250...0x4DBF, 0x4DC0...0x4DFF, 0x4E00...0x9FFF, 0xA000...0xA4CF, 0xA960...0xA97C, 0xAC00...0xD7A3, 0xF900...0xFAFF,
        0xFE10...0xFE19, 0xFE30...0xFE6B, 0xFF01...0xFF60, 0xFFE0...0xFFE6, 0x16FE0...0x18DF2, 0x1AFF0...0x1B2FB,
        0x1D300...0x1D356, 0x1D360...0x1D376, 0x1F200...0x1F265, 0x20000...0x3FFFD,
    ]
}

/// What `Character` says about itself, without a Unicode property lookup for the characters most text is made of. Markdown
/// asks this of nearly every character of a reply.
extension Character {
    /// `isWhitespace`.
    var isBlank: Bool {
        let value = unicodeScalars.first?.value ?? 0
        if value < 0x80 { return value == 0x20 || (0x09...0x0D).contains(value) }
        if (0xAC00...0xD7A3).contains(value) { return false }
        return isWhitespace
    }

    /// `isLetter`.
    var isAlphabetic: Bool {
        let value = unicodeScalars.first?.value ?? 0
        if value < 0x80 { return (0x41...0x5A).contains(value) || (0x61...0x7A).contains(value) }
        if (0xAC00...0xD7A3).contains(value) { return true }
        return isLetter
    }

    /// `isNumber`.
    var isNumeric: Bool {
        let value = unicodeScalars.first?.value ?? 0
        if value < 0x80 { return (0x30...0x39).contains(value) }
        if (0xAC00...0xD7A3).contains(value) { return false }
        return isNumber
    }
}

extension String {
    /// The characters as a string. `String.init` over a slice of an array finds out at run time what it was given, which
    /// costs more than the joining when the pieces are as short as words.
    init(joining characters: ArraySlice<Character>) {
        self.init()
        for character in characters { append(character) }
    }
}

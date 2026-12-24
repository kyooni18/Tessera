/// Turns frames into the bytes that draw them. It keeps the frame it drew last and writes only the cells that changed, with
/// as few cursor moves and style changes as it can. Each frame is one synchronized update (`CSI ? 2026`), so a terminal
/// that supports it never shows half a frame. When a page has moved up or down, the terminal is told to move its rows, and
/// only what is still different is written.
public struct TerminalRenderer: Sendable {
    public var colorDepth: ColorDepth
    /// Whether the terminal draws curly underlines (`CSI 4:3 m`); others get a straight one.
    public var supportsCurlyUnderline: Bool
    /// Whether a moved page is moved by the terminal (`DECSTBM` with `IL` and `DL`, which every VT100 descendant has) when
    /// that takes fewer bytes than writing it again.
    public var movesRows = true
    private var previous: TerminalFrame?

    public init(colorDepth: ColorDepth, supportsCurlyUnderline: Bool = false) {
        self.colorDepth = colorDepth
        self.supportsCurlyUnderline = supportsCurlyUnderline
    }

    /// Forgets the frame on screen, so the next frame is drawn whole: after a resize, a resume, or anything else that may
    /// have changed the screen behind the renderer's back.
    public mutating func invalidate() {
        previous = nil
    }

    public mutating func render(_ frame: TerminalFrame, cursor: TerminalCursor?) -> String {
        var out = "\u{1B}[?2026h\u{1B}[?25l"
        if let previous, previous.columns == frame.columns, previous.rows == frame.rows {
            let changes = Changes(from: previous, to: frame)
            if movesRows, let (move, moved) = Self.move(from: previous, to: frame, changes) {
                // Which is shorter depends on the text: rows of a table that differ in a few digits are not worth moving.
                let body = move.sequence + draw(frame, moved)
                let plain = moved.count * 4 < changes.count ? nil : draw(frame, changes)
                out += plain.map { $0.utf8.count <= body.utf8.count ? $0 : body } ?? body
            } else if changes.count > 0 {
                out += draw(frame, changes)
            }
        } else {
            out += "\u{1B}[0m\u{1B}[H\u{1B}[2J" + draw(frame, nil)
        }
        if let cursor, cursor.row < frame.rows, cursor.column < frame.columns, cursor.row >= 0, cursor.column >= 0 {
            out += "\u{1B}[\(cursor.row + 1);\(cursor.column + 1)H\u{1B}[\(cursor.shape.rawValue) q\u{1B}[?25h"
        }
        out += "\u{1B}[?2026l"
        previous = frame
        return out
    }

    /// The bytes that draw the changed cells of `frame`, or all of them.
    private func draw(_ frame: TerminalFrame, _ changes: Changes?) -> String {
        var out = ""
        var style: CellStyle?
        var at: (row: Int, column: Int)?
        for row in 0..<frame.rows {
            for column in 0..<frame.columns where changes?.cells[row * frame.columns + column] ?? true {
                let cell = frame[row, column]
                // The right half of a wide character is drawn with its left half.
                if cell.text.isEmpty { continue }
                if at.map({ $0.row != row || $0.column != column }) ?? true {
                    out += "\u{1B}[\(row + 1);\(column + 1)H"
                }
                if style != cell.style {
                    out += transition(from: style, to: cell.style)
                    style = cell.style
                }
                let wide = column + 1 < frame.columns && frame[row, column + 1].text.isEmpty
                let text = TextSafety.cell(cell.text)
                // A wide character that is replaced leaves half of its cells empty.
                if Self.hasDisputedWidth(text) || (wide && text == TextSafety.substitute) {
                    // Terminals disagree about the width of these. Blank both cells first, so a terminal that
                    // draws a narrow one leaves nothing behind, and place the next cell without trusting the cursor.
                    if wide { out += "  \u{1B}[\(row + 1);\(column + 1)H" }
                    out += Self.printable(text)
                    at = nil
                } else {
                    out += Self.printable(text)
                    at = (row, column + (wide ? 2 : 1))
                }
            }
        }
        if let style {
            out += "\u{1B}[0m"
            if style.link != nil { out += "\u{1B}]8;;\u{1B}\\" }
        }
        return out
    }

    /// The cells to draw to get from one frame to another of the same size. A changed half of a wide character draws the
    /// whole character, and a cell that used to be the right half of one redraws the character to its left, which the
    /// terminal has cut in two.
    private struct Changes {
        var cells: [Bool]
        var count = 0
        /// The rows and columns the changes lie in.
        var rows = 0..<0
        var columns = 0..<0

        /// Nothing is known about what the terminal shows in the rows `unknown`, so they are drawn whole.
        init(from previous: TerminalFrame, to frame: TerminalFrame, unknown: Range<Int> = 0..<0) {
            let width = frame.columns
            cells = Array(repeating: false, count: width * frame.rows)
            var left = width, right = 0
            for row in 0..<frame.rows {
                let start = row * width
                var isChanged = false
                for index in start..<(start + width) where unknown.contains(row) || frame.cells[index] != previous.cells[index] {
                    cells[index] = true
                    isChanged = true
                }
                guard isChanged else { continue }
                for column in 1..<max(1, width) where cells[start + column] {
                    if frame[row, column].text.isEmpty || previous[row, column].text.isEmpty { cells[start + column - 1] = true }
                    if column + 1 < width && frame[row, column + 1].text.isEmpty { cells[start + column + 1] = true }
                }
                if width > 1, cells[start], frame[row, 1].text.isEmpty { cells[start + 1] = true }
                // A character that a terminal draws wider than its cells lands on the ones after it, so they are drawn again.
                var damaged = 0
                for column in 0..<width {
                    if column < damaged { cells[start + column] = true }
                    guard cells[start + column], TerminalRenderer.hasDisputedWidth(frame.cells[start + column].text) else { continue }
                    damaged = max(damaged, column + TerminalRenderer.reach(frame.cells[start + column].text))
                }
                for column in 0..<width where cells[start + column] {
                    count += 1
                    left = min(left, column)
                    right = max(right, column + 1)
                }
                rows = (rows.isEmpty ? row : rows.lowerBound)..<(row + 1)
            }
            if left < right { columns = left..<right }
        }
    }

    // MARK: Moved rows

    /// Rows that the terminal moves: `rows` scroll up by `distance`, or down when it is negative.
    private struct Move {
        var rows: Range<Int>
        var distance: Int

        /// Deleting and inserting lines inside a scroll region, unlike scrolling it, never adds to the scrollback.
        var sequence: String {
            "\u{1B}[0m\u{1B}[\(rows.lowerBound + 1);\(rows.upperBound)r\u{1B}[\(rows.lowerBound + 1);1H"
                + "\u{1B}[\(abs(distance))\(distance > 0 ? "M" : "L")\u{1B}[r"
        }
    }

    /// The move that explains most of the changed rows, with the changes left after it, if there is one.
    /// Only the columns that changed are compared, so a page can move beside a rail that stays.
    private static func move(from previous: TerminalFrame, to frame: TerminalFrame, _ changes: Changes) -> (Move, Changes)? {
        // A small change is cheaper to write than to look into.
        guard changes.rows.count > 2, changes.count > 64 else { return nil }
        // Text alone is enough to guess by: whatever the guess gets wrong is still different afterwards, and drawn.
        func hash(_ frame: TerminalFrame, _ row: Int) -> UInt64 {
            var hash: UInt64 = 0xCBF2_9CE4_8422_2325
            for index in (row * frame.columns + changes.columns.lowerBound)..<(row * frame.columns + changes.columns.upperBound) {
                for byte in frame.cells[index].text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3 }
            }
            return hash
        }
        // Rows that look the same, such as blank ones, say nothing about where they came from.
        var origins: [UInt64: Int?] = [:]
        for row in changes.rows {
            let key = hash(previous, row)
            origins[key] = .some(origins[key] == nil ? row : nil)
        }
        var found: [Int: (count: Int, first: Int, last: Int)] = [:]
        for row in changes.rows {
            guard let origin = origins[hash(frame, row)] ?? nil, origin != row else { continue }
            let known = found[origin - row]
            found[origin - row] = ((known?.count ?? 0) + 1, known?.first ?? row, row)
        }
        // Ties go to the shortest move, and then up, so that the same frames always give the same bytes.
        guard let (distance, rows) = found.filter({ $0.value.count > 1 }).max(by: { a, b in
            (a.value.count, -abs(a.key), a.key) < (b.value.count, -abs(b.key), b.key)
        }) else { return nil }
        let move = Move(rows: min(rows.first, rows.first + distance)..<(max(rows.last, rows.last + distance) + 1), distance: distance)

        var moved = previous
        let width = frame.columns
        for row in move.rows where move.rows.contains(row + distance) {
            moved.cells.replaceSubrange((row * width)..<((row + 1) * width),
                                        with: previous.cells[((row + distance) * width)..<((row + distance + 1) * width)])
        }
        let unknown = distance > 0 ? (move.rows.upperBound - distance)..<move.rows.upperBound
            : move.rows.lowerBound..<(move.rows.lowerBound - distance)
        return (move, Changes(from: moved, to: frame, unknown: unknown))
    }

    /// The SGR (and OSC 8) bytes that change the pen from one style to the next. The pen is reset and set whole, which is
    /// a few bytes more than a minimal delta and never leaves an attribute behind.
    private func transition(from old: CellStyle?, to new: CellStyle) -> String {
        var out = "\u{1B}[0"
        let attributes = new.attributes
        if attributes.contains(.bold) { out += ";1" }
        if attributes.contains(.dim) { out += ";2" }
        if attributes.contains(.italic) { out += ";3" }
        if attributes.contains(.curlyUnderline) {
            out += supportsCurlyUnderline ? ";4:3" : ";4"
        } else if attributes.contains(.underline) {
            out += ";4"
        }
        if attributes.contains(.reverse) { out += ";7" }
        if attributes.contains(.strikethrough) { out += ";9" }
        out += Self.sgr(new.foreground.downsampled(to: colorDepth), background: false)
        out += Self.sgr(new.background.downsampled(to: colorDepth), background: true)
        out += "m"
        if old?.link != new.link {
            out += "\u{1B}]8;;\(new.link.map { Self.printable(TextSafety.link($0)) } ?? "")\u{1B}\\"
        }
        return out
    }

    private static func sgr(_ color: TerminalColor, background: Bool) -> String {
        switch color {
        case .default:
            return ""
        case .indexed(let index) where index < 8:
            return ";\((background ? 40 : 30) + Int(index))"
        case .indexed(let index) where index < 16:
            return ";\((background ? 100 : 90) + Int(index) - 8)"
        case .indexed(let index):
            return background ? ";48;5;\(index)" : ";38;5;\(index)"
        case .rgb(let rgb):
            return "\(background ? ";48;2;" : ";38;2;")\(rgb.red);\(rgb.green);\(rgb.blue)"
        }
    }

    /// The text with control characters replaced, so text from a model or a file can never drive the terminal.
    static func printable(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: TextSafety.isControl) else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.map { TextSafety.isControl($0) ? "\u{FFFD}" : $0 }))
    }

    /// Whether terminals give the text different widths, so the cell after it has to be placed. Measured in Apple Terminal and
    /// Ghostty, see `docs/terminal-widths.md`. Several scalars may be measured one by one or as a whole: emoji with a
    /// selector, a skin tone or a joiner, flags, keycaps, and letters with spacing vowel signs or joiners. Plain combining
    /// marks take no column anywhere.
    package static func hasDisputedWidth(_ text: String) -> Bool {
        guard text.utf8.count > 2 else { return false }
        let scalars = text.unicodeScalars
        guard let first = scalars.first else { return false }
        if scalars.index(after: scalars.startIndex) == scalars.endIndex { return hasDisputedWidth(first) }
        return scalars.dropFirst().contains { !TextSafety.isMark($0) || TextSafety.isHidden($0) || isEnclosing($0) }
    }

    /// Characters whose width changed between Unicode versions, or that a terminal here gives another width than Unicode.
    private static func hasDisputedWidth(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case ..<0x115F: return false
        case 0x115F...0x11FF, 0x2329...0x232A, 0x2630...0x2637, 0x268A...0x268F, 0x2E3A...0x2E3B, 0x3248...0x324F,
             0x4DC0...0x4DFF, 0xD7B0...0xD7FB, 0x16D63...0x16D6A, 0x16FE0...0x18DF2, 0x1AFF0...0x1B2FB, 0x1D300...0x1D376:
            return true
        case 0x1F000...0x1FAFF:
            return (0x1F1E6...0x1F265).contains(scalar.value) || !scalar.properties.isEmojiPresentation
        default: return false
        }
    }

    private static func isEnclosing(_ scalar: Unicode.Scalar) -> Bool { scalar.properties.generalCategory == .enclosingMark }

    /// The most columns a terminal moves for a text of disputed width: Apple Terminal draws the parts of a joined emoji beside
    /// each other, with a column for each joiner or tag, over the cells that follow.
    private static func reach(_ text: String) -> Int {
        text.unicodeScalars.dropFirst().reduce(2) { reach, scalar in
            if TextSafety.isMark(scalar) { return reach + (isEnclosing(scalar) ? 1 : 0) }
            return reach + (TextSafety.isHidden(scalar) ? 1 : 2)
        }
    }
}

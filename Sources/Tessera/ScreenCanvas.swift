import Foundation
import TesseraTerminal

/// A grid of terminal cells that a screen paints before a terminal draws it. Text goes in at a column and is clipped to its
/// width, so a column layout can place panels side by side. A wide character takes two cells: the second is empty, so a
/// run of cells never splits one.
public struct ScreenCanvas: Equatable, Sendable {
    public struct Cell: Equatable, Sendable {
        /// The character in this cell, or empty for the right half of a wide character.
        public var text: String
        public var style: ScreenLine.Style
        /// The original text, when the cell shows something else: a substitute for a hidden character, or a tab's blanks.
        /// Copying gives this back. It is empty in the cells of a tab after its first.
        var source: String?
    }

    /// One drawn run: the text, the column it starts at, and its style.
    public struct Span: Equatable, Sendable {
        public let column: Int
        public let text: String
        public let style: ScreenLine.Style
    }

    public let width: Int
    public let height: Int
    /// Read by `Theme.frame(of:)`, which goes through every cell of every frame.
    private(set) var rows: [[Cell]]

    /// A canvas of blank cells on `background`, which a region of the screen takes, such as the body beside the rail.
    public init(width: Int, height: Int, background: ScreenLine.Style.Background = .background) {
        self.width = max(0, width)
        self.height = max(0, height)
        let blank = Cell(text: " ", style: ScreenLine.Style(on: background))
        rows = Array(repeating: Array(repeating: blank, count: self.width), count: self.height)
    }

    /// The style a cell takes: a style without a background keeps the one the cell has.
    private func resolved(_ style: ScreenLine.Style, row: Int, column: Int) -> ScreenLine.Style {
        guard style.background == nil else { return style }
        var resolved = style
        resolved.background = rows[row][column].style.background
        return resolved
    }

    /// Blanks the halves of wide characters that extend beyond a nonempty paint range, keeping their styles.
    private mutating func clearSplitCharacters(row: Int, columns: Range<Int>) {
        let start = columns.lowerBound
        let end = columns.upperBound
        if start > 0, rows[row][start].text.isEmpty {
            rows[row][start - 1].text = " "
            rows[row][start - 1].source = nil
        }
        if end < width, rows[row][end].text.isEmpty {
            rows[row][end].text = " "
        }
        clearSplitTab(row: row, from: end)
    }

    /// Makes the rest of a tab whose start is gone ordinary blanks.
    private mutating func clearSplitTab(row: Int, from column: Int) {
        var column = column
        while column < width, rows[row][column].source?.isEmpty == true {
            rows[row][column].source = nil
            column += 1
        }
    }

    /// Writes `text` at `row`, `column`, clipped to `maxWidth` columns and to the canvas. Characters that would reorder the
    /// row or draw nothing show as U+FFFD, and a tab as blanks; copying a selection gives the original text.
    public mutating func write(_ text: String, row: Int, column: Int, style: ScreenLine.Style = .plain, maxWidth: Int? = nil) {
        guard row >= 0, row < height, column < width else { return }
        let limit = maxWidth.map { maxWidth in
            let (end, overflow) = column.addingReportingOverflow(maxWidth)
            return overflow ? (maxWidth > 0 ? width : 0) : min(width, end)
        } ?? width
        var col = max(0, column)
        for character in text {
            if let size = ScreenText.simpleColumns(of: character) {
                if col + size > limit { break }
                put(String(character), columns: size, row: row, column: col, style: style)
                col += size
                continue
            }
            let glyph = ScreenText.Glyph(character)
            if col + glyph.columns + (glyph.hidden == nil ? 0 : 1) > limit { break }
            if character == "\t" {
                for offset in 0..<glyph.columns {
                    put(" ", columns: 1, row: row, column: col + offset, style: style, source: offset == 0 ? "\t" : "")
                }
            } else if glyph.columns > 0 {
                put(glyph.text, columns: glyph.columns, row: row, column: col, style: style, source: glyph.source)
            }
            col += glyph.columns
            if let hidden = glyph.hidden {
                put(TextSafety.substitute, columns: 1, row: row, column: col, style: style, source: hidden)
                col += 1
            }
        }
    }

    /// Puts one character in its cell, or in two when it is wide.
    private mutating func put(_ text: String, columns: Int, row: Int, column: Int, style: ScreenLine.Style, source: String? = nil) {
        clearSplitCharacters(row: row, columns: column..<(column + columns))
        rows[row][column] = Cell(text: text, style: resolved(style, row: row, column: column), source: source)
        if columns == 2 {
            rows[row][column + 1] = Cell(text: "", style: resolved(style, row: row, column: column + 1))
        }
    }

    /// Paints `width` columns from `column` with the style, leaving the text as blank cells.
    public mutating func fill(row: Int, column: Int, width fillWidth: Int, style: ScreenLine.Style) {
        guard row >= 0, row < height, fillWidth > 0 else { return }
        let start = max(0, column)
        let (end, overflow) = column.addingReportingOverflow(fillWidth)
        let clippedEnd = overflow ? width : min(width, end)
        guard start < clippedEnd else { return }
        clearSplitCharacters(row: row, columns: start..<clippedEnd)
        for col in start..<clippedEnd {
            rows[row][col] = Cell(text: " ", style: resolved(style, row: row, column: col))
        }
    }

    /// Copies the first `columns` columns of `other`, in the rows `lines`, onto this canvas from `column`. A region drawn on a
    /// canvas of its own lands where it belongs, with the cells and styles it was drawn with. Wide characters cut by
    /// either edge of the copy are skipped.
    public mutating func place(_ other: ScreenCanvas, column: Int, lines: Range<Int>, columns: Int) {
        let copyWidth = min(columns, other.width)
        guard copyWidth > 0, width > 0, column > -copyWidth, column < width else { return }
        let first = max(0, -column)
        let end = first + min(copyWidth - first, width - max(0, column))
        let top = max(0, lines.lowerBound)
        let bottom = min(lines.upperBound, height, other.height)
        guard top < bottom else { return }

        for row in top..<bottom {
            var start = first
            var stop = end
            if other.rows[row][start].text.isEmpty { start += 1 }
            if stop < other.width, other.rows[row][stop].text.isEmpty { stop -= 1 }
            guard start < stop else { continue }

            clearSplitCharacters(row: row, columns: (column + start)..<(column + stop))
            for offset in start..<stop {
                rows[row][column + offset] = other.rows[row][offset]
            }
            // A tab cut by the left edge of the copy.
            clearSplitTab(row: row, from: column + start)
        }
    }

    /// The runs of one row, merged where the style does not change. Terminals draw each run at its column.
    public func spans(row: Int) -> [Span] {
        guard row >= 0, row < height else { return [] }
        var spans: [Span] = []
        var start = 0
        var text = ""
        var style = ScreenLine.Style.plain
        for (column, cell) in rows[row].enumerated() {
            if column > 0, cell.style != style {
                spans.append(Span(column: start, text: text, style: style))
                text = ""
                start = column
            }
            if text.isEmpty && column == start { style = cell.style }
            text += cell.text
        }
        if !text.isEmpty {
            spans.append(Span(column: start, text: text, style: style))
        }
        return spans
    }

    /// Changes the style of the cells in `columns` of `row`, keeping their text.
    public mutating func restyle(row: Int, columns: Range<Int>, _ change: (inout ScreenLine.Style) -> Void) {
        let lower = max(0, columns.lowerBound), upper = min(width, columns.upperBound)
        guard row >= 0, row < height, lower < upper else { return }
        for column in lower..<upper {
            change(&rows[row][column].style)
        }
    }

    /// The cell at `row`, `column`, or a blank one outside the canvas, where writing draws nothing either. Terminals that
    /// diff cells read the canvas through this.
    public subscript(row: Int, column: Int) -> Cell {
        guard row >= 0, row < height, column >= 0, column < width else {
            return Cell(text: " ", style: ScreenLine.Style(on: .background))
        }
        return rows[row][column]
    }

    /// The plain text of one row, with wide characters once each. Tests read rows through this.
    public func text(row: Int) -> String {
        guard row >= 0, row < height else { return "" }
        return rows[row].map(\.text).joined()
    }
}

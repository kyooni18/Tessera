import Foundation

/// A grid of terminal cells that a screen paints before a terminal draws it. Text goes in at a column and is clipped to its
/// width, so a column layout can place panels side by side. A wide character takes two cells: the second is empty, so a
/// run of cells never splits one.
public struct ScreenCanvas: Equatable, Sendable {
    public struct Cell: Equatable, Sendable {
        /// The character in this cell, or empty for the right half of a wide character.
        public var text: String
        public var style: ScreenLine.Style
    }

    /// One drawn run: the text, the column it starts at, and its style.
    public struct Span: Equatable, Sendable {
        public let column: Int
        public let text: String
        public let style: ScreenLine.Style
    }

    public let width: Int
    public let height: Int
    private var rows: [[Cell]]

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
        }
        if end < width, rows[row][end].text.isEmpty {
            rows[row][end].text = " "
        }
    }

    /// Writes `text` at `row`, `column`, clipped to `maxWidth` columns and to the canvas. A zero-width character joins the
    /// cell before it.
    public mutating func write(_ text: String, row: Int, column: Int, style: ScreenLine.Style = .plain, maxWidth: Int? = nil) {
        guard row >= 0, row < height, column < width else { return }
        let limit = min(width, maxWidth.map { column + $0 } ?? width)
        var col = max(0, column)
        var previous: Int?
        for character in text {
            let size = ScreenText.columns(of: character)
            if size == 0 {
                if let previous { rows[row][previous].text += String(character) }
                continue
            }
            if col + size > limit { break }
            clearSplitCharacters(row: row, columns: col..<(col + size))
            rows[row][col] = Cell(text: String(character), style: resolved(style, row: row, column: col))
            if size == 2 {
                rows[row][col + 1] = Cell(text: "", style: resolved(style, row: row, column: col + 1))
            }
            previous = col
            col += size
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

    /// The cell at `row`, `column`. Terminals that diff cells read the canvas through this.
    /// Changes the style of the cells in `columns` of `row`, keeping their text.
    public mutating func restyle(row: Int, columns: Range<Int>, _ change: (inout ScreenLine.Style) -> Void) {
        let lower = max(0, columns.lowerBound), upper = min(width, columns.upperBound)
        guard row >= 0, row < height, lower < upper else { return }
        for column in lower..<upper {
            change(&rows[row][column].style)
        }
    }

    public subscript(row: Int, column: Int) -> Cell {
        rows[row][column]
    }

    /// The plain text of one row, with wide characters once each. Tests read rows through this.
    public func text(row: Int) -> String {
        guard row >= 0, row < height else { return "" }
        return rows[row].map(\.text).joined()
    }
}

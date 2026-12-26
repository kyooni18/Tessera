/// A Markdown table laid out as a whole: every column as wide as its widest cell, the alignment of the separator row, and a
/// rule under the header. The Rust `markdown_lines_fit` joins the cells of each row alone, so its columns do not line up;
/// this is a deliberate improvement on it.
///
/// Every line it makes is at most `width` columns, so `Markdown.wrap` keeps it as it is.
struct MarkdownTable {
    enum Alignment { case left, center, right }

    /// One character of a cell, after inline markup is removed. A `\n` is a line break inside the cell.
    private struct Piece {
        var character: Character
        var style: ScreenLine.Style
        var columns: Int
        var isSpace: Bool { character.isBlank && character != "\u{a0}" }
    }
    private typealias Cell = [Piece]

    private static let gap = " │ "
    private static let gapColumns = 3
    /// A column that must shrink keeps at least this many columns. Below it a grid is harder to read than a stacked table.
    private static let narrowestShrunkColumn = 8

    private let header: [Cell]
    private let rows: [[Cell]]
    private let alignments: [Alignment]

    /// `isOpen` says that the last row ends the text, so it may still be arriving.
    init(header: String, separator: String, rows: [String], isOpen: Bool) {
        let headerCells = Self.cells(header)
        let separatorCells = Self.cells(separator)
        let count = max(headerCells.count, separatorCells.count, 1)
        alignments = (0..<count).map { $0 < separatorCells.count ? Self.alignment(separatorCells[$0]) : .left }
        self.header = Self.fitted(headerCells, count: count).map { Self.pieces($0, base: .bold) }

        var rows = rows
        if isOpen, let last = rows.last {
            // A lone pipe is the start of a row that has nothing to show yet.
            if Markdown.trim(last) == "|" { rows.removeLast() } else { rows[rows.count - 1] = Self.closingMarkers(last) }
        }
        self.rows = rows.map { Self.fitted(Self.cells($0), count: count).map { Self.pieces($0, base: .plain) } }
    }

    // MARK: Layout

    func lines(width: Int) -> [MarkdownLine] {
        let width = max(width, 1)
        guard let columns = columnWidths(width: width) else { return stacked(width: width) }
        var lines = gridRow(header, columns)
        let rule = columns.map { String(repeating: "─", count: $0) }.joined(separator: "─┼─")
        lines.append(MarkdownLine(spans: [ScreenLine(rule, Markdown.ruleStyle)]))
        for row in rows { lines += gridRow(row, columns) }
        return lines
    }

    /// The width of each column, or `nil` when the table cannot be a readable grid. Only the widest columns shrink. They keep
    /// their longest words whole when there is room for that.
    private func columnWidths(width: Int) -> [Int]? {
        let count = alignments.count
        var natural = Array(repeating: 1, count: count)
        var words = Array(repeating: 1, count: count)
        for row in [header] + rows {
            for (index, cell) in row.enumerated() {
                var line = 0
                var word = 0
                for piece in cell {
                    line = piece.character == "\n" ? 0 : line + piece.columns
                    word = piece.isSpace ? 0 : word + piece.columns
                    natural[index] = max(natural[index], line)
                    words[index] = max(words[index], word)
                }
            }
        }
        let available = width - Self.gapColumns * (count - 1)
        if natural.reduce(0, +) <= available { return natural }
        if count == 1 { return [width] }

        // One very long word must not squeeze every other column.
        let floors = zip(words, natural).map { min($0, $1, available / 2) }
        for floors in [floors, Array(repeating: 1, count: count)] {
            guard let columns = Self.shrink(natural, floors: floors, available: available) else { continue }
            let isReadable = zip(columns, natural).allSatisfy { $0 == $1 || $0 >= Self.narrowestShrunkColumn }
            if isReadable { return columns }
        }
        return nil
    }

    /// Lowers one common limit over all columns until they fit, so narrow columns keep their width.
    private static func shrink(_ natural: [Int], floors: [Int], available: Int) -> [Int]? {
        // A column is never narrower than one cell, so that is what has to fit.
        guard floors.reduce(0, { $0 + max($1, 1) }) <= available else { return nil }
        func columns(_ limit: Int) -> [Int] { zip(natural, floors).map { min($0, max($1, limit)) } }
        var low = 1
        var high = available
        while low < high {
            let middle = (low + high + 1) / 2
            if columns(middle).reduce(0, +) <= available { low = middle } else { high = middle - 1 }
        }
        var result = columns(low)
        var left = available - result.reduce(0, +)
        for index in result.indices where left > 0 && result[index] == low && result[index] < natural[index] {
            result[index] += 1
            left -= 1
        }
        return result
    }

    private func gridRow(_ row: [Cell], _ columns: [Int]) -> [MarkdownLine] {
        let cells = zip(row, columns).map { Self.wrap($0, width: $1) }
        return (0..<(cells.map(\.count).max() ?? 1)).map { index in
            var spans: [ScreenLine] = []
            // Blanks take the rule's style: no cell has it, so a mark that starts a cell cannot join the blank before it.
            var blank = ""
            for (column, wrapped) in cells.enumerated() {
                if column > 0 { blank += Self.gap }
                let line = index < wrapped.count ? wrapped[index] : []
                let free = columns[column] - line.reduce(0) { $0 + $1.columns }
                let before = switch alignments[column] {
                case .left: 0
                case .center: free / 2
                case .right: free
                }
                blank += String(repeating: " ", count: before)
                if !line.isEmpty {
                    if !blank.isEmpty { spans.append(ScreenLine(blank, Markdown.ruleStyle)) }
                    blank = ""
                    spans += Self.spans(line)
                }
                if column < cells.count - 1 { blank += String(repeating: " ", count: free - before) }
            }
            if !blank.isEmpty { spans.append(ScreenLine(blank, Markdown.ruleStyle)) }
            return MarkdownLine(spans: spans)
        }
    }

    /// Each row as a block of `header: value` lines, for a table with too many columns for the width.
    private func stacked(width: Int) -> [MarkdownLine] {
        let hanging = width >= 12 ? 2 : 0
        func block(_ cell: Cell) -> [MarkdownLine] {
            Self.wrap(cell, width: width, hanging: hanging).enumerated().map { index, line in
                let indent = index > 0 && hanging > 0 ? [ScreenLine(String(repeating: " ", count: hanging), Markdown.ruleStyle)] : []
                return MarkdownLine(spans: indent + Self.spans(line))
            }
        }
        if rows.isEmpty { return header.filter { !$0.isEmpty }.flatMap(block) }

        let labels = header.map { cell -> Cell in
            guard !cell.isEmpty else { return [] }
            let name = cell.map { $0.character == "\n" ? Piece(character: " ", style: $0.style, columns: 1) : $0 }
            return name + [Piece(character: ":", style: .muted, columns: 1), Piece(character: " ", style: .muted, columns: 1)]
        }
        let rule = MarkdownLine(spans: [ScreenLine(String(repeating: "─", count: min(width, 22)), Markdown.ruleStyle)])
        var lines: [MarkdownLine] = []
        for (index, row) in rows.enumerated() {
            if index > 0 { lines.append(rule) }
            for (label, value) in zip(labels, row) where !(label.isEmpty && value.isEmpty) { lines += block(label + value) }
        }
        return lines
    }

    // MARK: Cells

    /// The rows of one cell. Words move whole when they fit a row, and blanks at a break are dropped. Rows after the first
    /// are `hanging` columns narrower.
    private static func wrap(_ cell: Cell, width: Int, hanging: Int = 0) -> [Cell] {
        var rows: [Cell] = [[]]
        var used = 0
        var blanks: Cell = []
        var index = 0
        func limit() -> Int { rows.count == 1 ? width : width - hanging }
        func newRow() {
            rows.append([])
            used = 0
            blanks = []
        }
        while index < cell.count {
            let piece = cell[index]
            if piece.character == "\n" {
                newRow()
                index += 1
                continue
            }
            if piece.isSpace {
                if used > 0 { blanks.append(piece) }
                index += 1
                continue
            }
            var end = index
            var word = 0
            while end < cell.count, !cell[end].isSpace {
                word += cell[end].columns
                end += 1
            }
            let blankColumns = blanks.reduce(0) { $0 + $1.columns }
            if used > 0, used + blankColumns + word > limit() { newRow() }
            rows[rows.count - 1] += blanks
            used += blanks.reduce(0) { $0 + $1.columns }
            blanks = []
            for var piece in cell[index..<end] {
                if used > 0, used + piece.columns > limit() { newRow() }
                if piece.columns > limit() { piece = Piece(character: "…", style: piece.style, columns: 1) }
                rows[rows.count - 1].append(piece)
                used += piece.columns
            }
            index = end
        }
        return rows
    }

    private static func pieces(_ text: String, base: ScreenLine.Style) -> Cell {
        var text = text
        if text.contains("<") { text = Markdown.breakingLines(text) }
        // Neighbours in one style are joined first, because a mark may belong to the character before it.
        var runs: [ScreenLine] = []
        for span in Markdown.inline(text, base: base) {
            if let last = runs.last, last.style == span.style {
                runs[runs.count - 1] = ScreenLine(last.text + span.text, span.style)
            } else {
                runs.append(span)
            }
        }
        return runs.flatMap { run in
            run.text.map { character in
                switch character {
                case "\n": Piece(character: "\n", style: run.style, columns: 0)
                case "\t": Piece(character: " ", style: run.style, columns: 1)
                default: Piece(character: character, style: run.style, columns: ScreenText.columns(of: character))
                }
            }
        }
    }

    private static func spans(_ line: Cell) -> [ScreenLine] {
        var spans: [ScreenLine] = []
        var text = ""
        for (index, piece) in line.enumerated() {
            text.append(piece.character)
            if index + 1 == line.count || line[index + 1].style != piece.style {
                spans.append(ScreenLine(text, piece.style))
                text = ""
            }
        }
        return spans
    }

    // MARK: Source rows

    /// The trimmed cells of a source row. One pipe at each end is the row's border. An escaped pipe and a pipe inside a code
    /// span are text.
    static func cells(_ line: String) -> [String] {
        let content = Array(Markdown.trim(line))
        var cells: [String] = []
        var cell = ""
        var index = content.first == "|" ? 1 : 0
        while index < content.count {
            let character = content[index]
            if character == "\\", index + 1 < content.count {
                cell.append(character)
                cell.append(content[index + 1])
                index += 2
            } else if character == "`" {
                let ticks = content[index...].prefix(while: { $0 == "`" }).count
                let end = codeEnd(content, from: index + ticks, ticks: ticks)
                let code = String(joining: content[index..<(end ?? index + ticks)])
                // Code keeps its backslashes, except the one that GitHub's tables ask for before a pipe.
                cell += end == nil ? code : code.replacing("\\|", with: "|")
                index = end ?? index + ticks
            } else if character == "|" {
                cells.append(Markdown.trim(cell))
                cell = ""
                index += 1
            } else {
                cell.append(character)
                index += 1
            }
        }
        if content.last != "|" || !cell.isEmpty { cells.append(Markdown.trim(cell)) }
        return cells
    }

    /// Where a code span ends, by the rule `Markdown.inline` uses: at the first run of as many backticks.
    private static func codeEnd(_ content: [Character], from start: Int, ticks: Int) -> Int? {
        var run = 0
        for index in start..<max(start, content.count) {
            run = content[index] == "`" ? run + 1 : 0
            if run == ticks { return index + 1 }
        }
        return nil
    }

    /// `cells` as exactly `count` cells. Extra ones usually come from a pipe that should have been escaped, so they stay
    /// readable in the last cell.
    private static func fitted(_ cells: [String], count: Int) -> [String] {
        guard cells.count > count else { return cells + Array(repeating: "", count: count - cells.count) }
        var cells = cells
        while cells.count > count, cells.last == "" { cells.removeLast() }
        return Array(cells[..<(count - 1)]) + [cells[(count - 1)...].joined(separator: " | ")]
    }

    private static func alignment(_ cell: String) -> Alignment {
        guard cell.last == ":", cell.contains("-") else { return .left }
        return cell.first == ":" ? .center : .right
    }

    /// An unfinished row with its open code or bold closed, so that the markers do not widen a column until their end arrives.
    private static func closingMarkers(_ line: String) -> String {
        let content = Array(Markdown.trim(line))
        guard content.last != "|" else { return line }
        var isBold = false
        var index = 0
        while index < content.count {
            switch content[index] {
            case "\\": index += 2
            case "|":
                isBold = false
                index += 1
            case "`":
                let ticks = content[index...].prefix(while: { $0 == "`" }).count
                guard let end = codeEnd(content, from: index + ticks, ticks: ticks) else {
                    return String(joining: content[...]) + String(repeating: "`", count: ticks) + (isBold ? "**" : "")
                }
                index = end
            case "*" where index + 1 < content.count && content[index + 1] == "*":
                isBold.toggle()
                index += 2
            case "*" where isBold && index + 1 == content.count:
                return String(joining: content[...]) + "*"
            default: index += 1
            }
        }
        return isBold ? String(joining: content[...]) + "**" : line
    }
}

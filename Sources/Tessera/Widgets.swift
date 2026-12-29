import Foundation

/// A rectangle of cells on a canvas.
public struct Rect: Equatable, Sendable {
    public var row: Int
    public var column: Int
    public var width: Int
    public var height: Int

    public init(row: Int, column: Int, width: Int, height: Int) {
        self.row = row
        self.column = column
        self.width = max(0, width)
        self.height = max(0, height)
    }

    public init(width: Int, height: Int) { self.init(row: 0, column: 0, width: width, height: height) }

    public func inset(_ amount: Int) -> Rect {
        Rect(row: row + amount, column: column + amount, width: width - 2 * amount, height: height - 2 * amount)
    }

    /// Splits off the first `rows` rows. The rest is below.
    public func splitTop(_ rows: Int) -> (top: Rect, bottom: Rect) {
        let rows = max(0, min(rows, height))
        return (Rect(row: row, column: column, width: width, height: rows),
                Rect(row: row + rows, column: column, width: width, height: height - rows))
    }

    /// Splits off the last `rows` rows. The rest is above.
    public func splitBottom(_ rows: Int) -> (top: Rect, bottom: Rect) {
        let rows = max(0, min(rows, height))
        return splitTop(height - rows)
    }

    /// Splits off the first `columns` columns. The rest is to the right.
    public func splitLeft(_ columns: Int) -> (left: Rect, right: Rect) {
        let columns = max(0, min(columns, width))
        return (Rect(row: row, column: column, width: columns, height: height),
                Rect(row: row, column: column + columns, width: width - columns, height: height))
    }
}

extension ScreenCanvas {
    /// Draws a one-cell border around `rect` with an optional title in the top edge. The content goes in `rect.inset(1)`.
    public mutating func drawBox(_ rect: Rect, title: String? = nil, border: ScreenLine.Style = ScreenLine.Style(.border),
                                 titleStyle: ScreenLine.Style = ScreenLine.Style(.accent, bold: true)) {
        guard rect.width >= 2, rect.height >= 2 else { return }
        let right = rect.column + rect.width - 1, bottom = rect.row + rect.height - 1
        write("╭" + String(repeating: "─", count: rect.width - 2) + "╮", row: rect.row, column: rect.column, style: border)
        write("╰" + String(repeating: "─", count: rect.width - 2) + "╯", row: bottom, column: rect.column, style: border)
        if rect.height > 2 {
            for row in (rect.row + 1)..<bottom {
                write("│", row: row, column: rect.column, style: border)
                write("│", row: row, column: right, style: border)
            }
        }
        if let title, rect.width > 6 {
            write(" " + ScreenText.fit(title, rect.width - 6) + " ", row: rect.row, column: rect.column + 2, style: titleStyle)
        }
    }

    /// Draws a horizontal gauge `width` cells wide, filled to `fraction` (0...1) in eighths of a cell. Normally the
    /// cells after the filled part carry a light `empty` track. With `separate` that track is not drawn, so the cells
    /// after the bar stay as the canvas had them and a neighbouring bar stays apart instead of the two merging into
    /// one slab.
    public mutating func drawBar(row: Int, column: Int, width: Int, fraction: Double,
                                 fill: ScreenLine.Style, empty: ScreenLine.Style = ScreenLine.Style(.borderDim),
                                 separate: Bool = false) {
        guard width > 0 else { return }
        let eighths = Int((min(1, max(0, fraction)) * Double(width) * 8).rounded())
        let full = eighths / 8, partial = eighths % 8
        let blocks = ["", "▏", "▎", "▍", "▌", "▋", "▊", "▉"]
        write(String(repeating: "█", count: full), row: row, column: column, style: fill)
        var used = full
        if partial > 0, full < width {
            write(blocks[partial], row: row, column: column + full, style: fill)
            used += 1
        }
        if !separate, used < width {
            write(String(repeating: "▁", count: width - used), row: row, column: column + used, style: empty)
        }
    }

    /// Writes `text` right-aligned so that it ends at the right edge of `rect`.
    public mutating func writeRight(_ text: String, row: Int, in rect: Rect, style: ScreenLine.Style = .plain) {
        writeRight(text, row: row, in: rect.column..<(rect.column + rect.width), style: style)
    }

    /// Writes `text` right-aligned so that it ends at the end of `columns`.
    public mutating func writeRight(_ text: String, row: Int, in columns: Range<Int>, style: ScreenLine.Style = .plain) {
        let size = ScreenText.columns(of: text)
        write(text, row: row, column: columns.lowerBound + max(0, columns.count - size), style: style, maxWidth: columns.count)
    }
}

/// The selection and scroll offset of a list: moving keeps the selection in view.
public struct ListState: Equatable, Sendable {
    public var selection = 0
    public var offset = 0

    public init() {}

    public mutating func move(by delta: Int, count: Int, visible: Int) {
        guard count > 0 else { selection = 0; offset = 0; return }
        selection = min(count - 1, max(0, selection + delta))
        reveal(count: count, visible: visible)
    }

    /// Clamps after the list or the viewport changed size, and scrolls to keep the selection in view.
    public mutating func reveal(count: Int, visible: Int) {
        selection = min(max(0, count - 1), max(0, selection))
        let visible = max(1, visible)
        if selection < offset { offset = selection }
        if selection >= offset + visible { offset = selection - visible + 1 }
        offset = min(offset, max(0, count - visible))
    }
}

/// A scrolling window over lines, for a log that follows its tail until the reader scrolls up.
public struct Scroller: Equatable, Sendable {
    /// Lines hidden below the window. Zero follows the tail.
    public var fromBottom = 0

    public init() {}

    public var isFollowing: Bool { fromBottom == 0 }

    public mutating func scroll(by delta: Int, count: Int, visible: Int) {
        fromBottom = min(max(0, count - visible), max(0, fromBottom - delta))
    }

    /// The index range of lines to draw.
    public func window(count: Int, visible: Int) -> Range<Int> {
        let end = max(0, count - min(fromBottom, max(0, count - visible)))
        return max(0, end - visible)..<end
    }
}

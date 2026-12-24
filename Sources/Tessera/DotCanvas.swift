/// A patch of braille dots, two across and four down in each cell, for sloping lines, sparklines and charts. Dots are placed
/// from the top left corner in fractions of a dot; what lies outside is left out. A cell has one style: where marks share a
/// cell, the one on the highest layer gives it its style, and the last one drawn among equals.
public struct DotCanvas: Equatable, Sendable {
    /// The size in cells.
    public let columns: Int, rows: Int
    /// The size in dots.
    public var width: Int { columns * 2 }
    public var height: Int { rows * 4 }

    private struct Cell: Equatable, Sendable {
        var dots: UInt8 = 0
        var layer = Int.min
        var style = ScreenLine.Style.plain
    }
    private var cells: [Cell]
    /// The bit of each dot in U+2800...U+28FF, by row and then column.
    private static let bits: [UInt8] = [0x01, 0x08, 0x02, 0x10, 0x04, 0x20, 0x40, 0x80]

    public init(columns: Int, rows: Int) {
        self.columns = max(0, columns)
        self.rows = max(0, rows)
        cells = Array(repeating: Cell(), count: self.columns * self.rows)
    }

    public mutating func set(x: Double, y: Double, style: ScreenLine.Style = .plain, layer: Int = 0) {
        guard x >= 0, y >= 0, x < Double(width), y < Double(height) else { return }
        let x = Int(x), y = Int(y), index = (y / 4) * columns + x / 2
        cells[index].dots |= Self.bits[(y % 4) * 2 + x % 2]
        if layer >= cells[index].layer {
            cells[index].layer = layer
            cells[index].style = style
        }
    }

    /// Draws a straight line, both ends included. A `dash` draws `on` dots and leaves out `off`, counted from where the line
    /// enters the patch.
    public mutating func line(from start: (x: Double, y: Double), to end: (x: Double, y: Double), style: ScreenLine.Style = .plain,
                              layer: Int = 0, dash: (on: Int, off: Int)? = nil) {
        let dx = end.x - start.x, dy = end.y - start.y
        guard start.x.isFinite, start.y.isFinite, dx.isFinite, dy.isFinite else { return }
        // Clipped first (Liang-Barsky), so a line to a far point costs no more than the patch is wide.
        var first = 0.0, last = 1.0
        for (step, room) in [(-dx, start.x), (dx, Double(width) - start.x), (-dy, start.y), (dy, Double(height) - start.y)] {
            if step == 0 {
                if room < 0 { return }
            } else if step < 0 {
                first = max(first, room / step)
            } else {
                last = min(last, room / step)
            }
        }
        guard first <= last else { return }
        let count = max(1, Int((max(abs(dx), abs(dy)) * (last - first)).rounded(.up)))
        let on = max(1, dash?.on ?? 1), off = max(0, dash?.off ?? 0)
        for index in 0...count where off == 0 || index % (on + off) < on {
            let at = first + (last - first) * Double(index) / Double(count)
            set(x: start.x + dx * at, y: start.y + dy * at, style: style, layer: layer)
        }
    }

    /// Writes the cells that have dots onto `canvas`, with the patch's top left cell at `row`, `column`. The others keep what
    /// the canvas has there.
    public func draw(on canvas: inout ScreenCanvas, row: Int, column: Int) {
        for (index, cell) in cells.enumerated() where cell.dots != 0 {
            let column = column + index % columns
            // `write` would move a cell left of the canvas into its first column.
            guard column >= 0 else { continue }
            canvas.write(String(UnicodeScalar(0x2800 + UInt32(cell.dots))!), row: row + index / columns, column: column, style: cell.style)
        }
    }
}

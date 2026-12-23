/// Turns a frame into an SVG image, so a screen can be seen without a terminal: in a README, a test, or a review. The same
/// frame always gives the same text.
///
/// Every cell is 9 by 18 units. Characters are placed one by one, so a font with other widths never shifts the rest of a
/// row, and a wide character is centred in its two cells. Box lines and block elements are drawn as shapes, so they join
/// across rows in any font. The cursor does not blink.
public struct SVGRenderer: Sendable {
    /// The colours of cells that use the terminal's own foreground and background.
    public var foreground: RGB
    public var background: RGB
    /// The cursor's colour, or `nil` for the default foreground.
    public var cursorColor: RGB?
    /// A CSS font family list.
    public var fontFamily: String
    /// The image's accessible name.
    public var title: String?

    public static let monospace = "ui-monospace, SFMono-Regular, Menlo, Consolas, 'DejaVu Sans Mono', monospace"

    public init(foreground: RGB, background: RGB, cursorColor: RGB? = nil, fontFamily: String = SVGRenderer.monospace,
                title: String? = nil) {
        self.foreground = foreground
        self.background = background
        self.cursorColor = cursorColor
        self.fontFamily = fontFamily
        self.title = title
    }

    static let cellWidth = 9
    static let cellHeight = 18
    private static let fontSize = 15
    /// The text baseline, below the top of a row.
    private static let baseline = 14

    /// A character with its colours settled: reverse video and the cursor are already applied.
    private struct Glyph {
        var column: Int
        var width: Int
        var text: String
        var pen: Pen
        var background: RGB
    }

    private struct Pen: Equatable {
        var color: RGB
        var attributes: TextAttributes
        var link: String?
    }

    private struct Fill {
        var column: Int, width: Int, row: Int, height: Int
        var color: RGB
    }

    public func render(_ frame: TerminalFrame, cursor: TerminalCursor? = nil) -> String {
        let width = frame.columns * Self.cellWidth, height = frame.rows * Self.cellHeight
        var out = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(width)\" height=\"\(height)\" "
        out += "viewBox=\"0 0 \(width) \(height)\">\n"
        if let title { out += "<title>\(Self.escaped(TextSafety.line(title)))</title>\n" }
        out += "<rect width=\"\(width)\" height=\"\(height)\" fill=\"\(Self.hex(background))\"/>\n"

        let cursor = cursor.flatMap { Self.placed($0, in: frame) }
        let rows = (0..<frame.rows).map { glyphs(of: frame, row: $0, cursor: cursor) }
        let fills = self.fills(of: rows)
        if !fills.isEmpty {
            out += "<g shape-rendering=\"crispEdges\">\n"
            for fill in fills {
                out += Self.rect(x: fill.column * Self.cellWidth, y: fill.row * Self.cellHeight, width: fill.width * Self.cellWidth,
                                 height: fill.height * Self.cellHeight, attributes: "fill=\"\(Self.hex(fill.color))\"")
            }
            out += "</g>\n"
        }

        out += "<g font-family=\"\(Self.escaped(fontFamily))\" font-size=\"\(Self.fontSize)\" fill=\"\(Self.hex(foreground))\">\n"
        for (row, glyphs) in rows.enumerated() {
            var start = 0
            while start < glyphs.count {
                var end = start + 1
                while end < glyphs.count, glyphs[end].pen == glyphs[start].pen { end += 1 }
                out += run(glyphs[start..<end], row: row)
                start = end
            }
        }
        out += "</g>\n"

        if let cursor { out += bar(for: cursor, in: frame) }
        return out + "</svg>\n"
    }

    // MARK: Cells

    /// The cursor on the left half of the character it is on, or `nil` when it is outside the frame.
    private static func placed(_ cursor: TerminalCursor, in frame: TerminalFrame) -> TerminalCursor? {
        guard (0..<frame.rows).contains(cursor.row), (0..<frame.columns).contains(cursor.column) else { return nil }
        var cursor = cursor
        if cursor.column > 0, frame[cursor.row, cursor.column].text.isEmpty, !frame[cursor.row, cursor.column - 1].text.isEmpty {
            cursor.column -= 1
        }
        return cursor
    }

    private static func isWide(_ frame: TerminalFrame, row: Int, column: Int) -> Bool {
        !frame[row, column].text.isEmpty && column + 1 < frame.columns && frame[row, column + 1].text.isEmpty
    }

    private func glyphs(of frame: TerminalFrame, row: Int, cursor: TerminalCursor?) -> [Glyph] {
        var glyphs: [Glyph] = []
        var column = 0
        while column < frame.columns {
            let cell = frame[row, column]
            let width = Self.isWide(frame, row: row, column: column) ? 2 : 1
            var front = rgb(cell.style.foreground, default: foreground)
            var back = rgb(cell.style.background, default: background)
            if cell.style.attributes.contains(.reverse) { swap(&front, &back) }
            if let cursor, cursor.row == row, cursor.column == column, Self.isBlock(cursor.shape) {
                front = back
                back = cursorColor ?? foreground
            }
            let text = Self.drawable(TextSafety.cell(cell.text))
            let pen = Pen(color: front, attributes: cell.style.attributes.subtracting(.reverse),
                          link: cell.style.link.map(TextSafety.link).flatMap(Self.safeLink))
            glyphs.append(Glyph(column: column, width: width, text: text, pen: pen, background: back))
            column += width
        }
        return glyphs
    }

    private func rgb(_ color: TerminalColor, default fallback: RGB) -> RGB {
        switch color {
        case .default: return fallback
        case .rgb(let rgb): return rgb
        case .indexed(let index): return TerminalColor.rgb(ofIndex: index)
        }
    }

    /// The backgrounds that differ from the default one. Neighbours of one colour join, and so do equal spans on
    /// consecutive rows, which also keeps seams out of a scaled image.
    private func fills(of rows: [[Glyph]]) -> [Fill] {
        var fills: [Fill] = []
        var above: [Int] = []
        for (row, glyphs) in rows.enumerated() {
            var spans: [Fill] = []
            for glyph in glyphs where glyph.background != background {
                if let last = spans.last, last.column + last.width == glyph.column, last.color == glyph.background {
                    spans[spans.count - 1].width += glyph.width
                } else {
                    spans.append(Fill(column: glyph.column, width: glyph.width, row: row, height: 1, color: glyph.background))
                }
            }
            above = spans.map { span in
                if let index = above.first(where: {
                    fills[$0].column == span.column && fills[$0].width == span.width && fills[$0].color == span.color
                }) {
                    fills[index].height += 1
                    return index
                }
                fills.append(span)
                return fills.count - 1
            }
        }
        return fills
    }

    // MARK: Runs

    /// Glyphs next to each other in one pen.
    private func run(_ glyphs: ArraySlice<Glyph>, row: Int) -> String {
        guard let first = glyphs.first, let last = glyphs.last else { return "" }
        let pen = first.pen
        let top = row * Self.cellHeight
        let left = first.column * Self.cellWidth, right = (last.column + last.width) * Self.cellWidth
        var body = ""
        var shapes = CellShapes()

        var index = glyphs.startIndex
        while index < glyphs.endIndex {
            let glyph = glyphs[index]
            var next = index + 1
            let x = glyph.column * Self.cellWidth
            if glyph.width == 1, CellShapes.stretches(glyph.text) {
                while next < glyphs.endIndex, glyphs[next].text == glyph.text, glyphs[next].width == 1 { next += 1 }
            }
            if glyph.width == 1, shapes.add(glyph.text, x: x, y: top, width: (next - index) * Self.cellWidth) {
                index = next
                continue
            }
            next = index + 1
            if Self.isSimple(glyph) {
                while next < glyphs.endIndex, Self.isSimple(glyphs[next]) { next += 1 }
                let columns = glyphs[index..<next].map { String($0.column * Self.cellWidth) }.joined(separator: " ")
                body += text(glyphs[index..<next].map(\.text).joined(), x: columns, y: top + Self.baseline, pen: pen)
            } else if !glyph.text.allSatisfy(\.isWhitespace) {
                let center = glyph.width == 2
                body += text(glyph.text, x: String(center ? x + Self.cellWidth : x), y: top + Self.baseline, pen: pen, centered: center)
            }
            index = next
        }

        let color = pen.color == foreground ? "" : " fill=\"\(Self.hex(pen.color))\""
        if !shapes.filled.isEmpty { body += "<path d=\"\(shapes.filled)\"\(color)/>" }
        for (path, thickness) in [(shapes.light, 1), (shapes.heavy, 3)] where !path.isEmpty {
            body += stroke(path, pen.color, thickness)
        }
        if pen.attributes.contains(.curlyUnderline) {
            // One wave for each cell.
            let waves = String(repeating: "q2.25 -3 4.5 0t4.5 0", count: (right - left) / Self.cellWidth)
            body += stroke("M\(left) \(top + 16)\(waves)", pen.color, 1)
        } else if pen.attributes.contains(.underline) {
            body += stroke("M\(left) \(top + 16).5H\(right)", pen.color, 1)
        }
        if pen.attributes.contains(.strikethrough) {
            body += stroke("M\(left) \(top + 9).5H\(right)", pen.color, 1)
        }

        if let link = pen.link {
            // The clear rectangle makes the whole run clickable, not only its ink.
            let target = "<rect x=\"\(left)\" y=\"\(top)\" width=\"\(right - left)\" height=\"\(Self.cellHeight)\" fill=\"none\" pointer-events=\"all\"/>"
            body = "<a href=\"\(Self.escaped(link))\">\(target)\(body)</a>"
        }
        guard !body.isEmpty else { return "" }
        return (pen.attributes.contains(.dim) ? "<g opacity=\"0.6\">\(body)</g>" : body) + "\n"
    }

    /// Whether the glyph can share a text element, which places its characters with one position each. SVG viewers count
    /// positions differently for clusters and for characters outside the BMP, and join letters of some scripts.
    private static func isSimple(_ glyph: Glyph) -> Bool {
        let scalars = glyph.text.unicodeScalars
        guard glyph.width == 1, scalars.count == 1, let scalar = scalars.first else { return false }
        return (0x21...0x7E).contains(scalar.value) || (0xAE...0x24F).contains(scalar.value)
    }

    private func text(_ content: String, x: String, y: Int, pen: Pen, centered: Bool = false) -> String {
        var out = "<text x=\"\(x)\" y=\"\(y)\""
        if centered { out += " text-anchor=\"middle\"" }
        if pen.color != foreground { out += " fill=\"\(Self.hex(pen.color))\"" }
        if pen.attributes.contains(.bold) { out += " font-weight=\"bold\"" }
        if pen.attributes.contains(.italic) { out += " font-style=\"italic\"" }
        return out + ">\(Self.escaped(content))</text>"
    }

    private func stroke(_ path: String, _ color: RGB, _ thickness: Int) -> String {
        "<path d=\"\(path)\" fill=\"none\" stroke=\"\(Self.hex(color))\"\(thickness == 1 ? "" : " stroke-width=\"\(thickness)\"")/>"
    }

    // MARK: Cursor

    private static func isBlock(_ shape: TerminalCursor.Shape) -> Bool {
        shape == .default || shape == .block || shape == .blinkingBlock
    }

    /// A bar or underline cursor. A block is part of its cell's colours.
    private func bar(for cursor: TerminalCursor, in frame: TerminalFrame) -> String {
        let x = cursor.column * Self.cellWidth, y = cursor.row * Self.cellHeight
        let color = "fill=\"\(Self.hex(cursorColor ?? foreground))\""
        switch cursor.shape {
        case .default, .block, .blinkingBlock:
            return ""
        case .bar, .blinkingBar:
            return Self.rect(x: x, y: y, width: 2, height: Self.cellHeight, attributes: color)
        case .underline, .blinkingUnderline:
            let width = Self.isWide(frame, row: cursor.row, column: cursor.column) ? 2 : 1
            return Self.rect(x: x, y: y + Self.cellHeight - 2, width: width * Self.cellWidth, height: 2, attributes: color)
        }
    }

    // MARK: Text

    private static func rect(x: Int, y: Int, width: Int, height: Int, attributes: String) -> String {
        "<rect x=\"\(x)\" y=\"\(y)\" width=\"\(width)\" height=\"\(height)\" \(attributes)/>\n"
    }

    private static func hex(_ color: RGB) -> String {
        let value = 1 << 24 | Int(color.red) << 16 | Int(color.green) << 8 | Int(color.blue)
        return "#" + String(value, radix: 16).dropFirst()
    }

    /// The text without control characters and the noncharacters XML forbids.
    private static func drawable(_ text: String) -> String {
        func isDropped(_ scalar: Unicode.Scalar) -> Bool {
            scalar.value < 0x20 || (0x7F...0x9F).contains(scalar.value) || scalar.value == 0xFFFE || scalar.value == 0xFFFF
        }
        guard text.unicodeScalars.contains(where: isDropped) else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.filter { !isDropped($0) }))
    }

    private static func escaped(_ text: String) -> String {
        var out = ""
        for scalar in drawable(text).unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    /// The link when its scheme is one that cannot run anything. A link with control characters or spaces is refused.
    private static func safeLink(_ link: String) -> String? {
        guard drawable(link) == link, !link.contains(" "), let colon = link.firstIndex(of: ":") else { return nil }
        return ["http", "https", "mailto"].contains(link[..<colon].lowercased()) ? link : nil
    }
}

/// Box lines and block elements as SVG paths, in the cell size of `SVGRenderer`.
private struct CellShapes {
    var filled = ""
    var light = ""
    var heavy = ""

    /// Whether equal neighbours draw as one shape.
    static func stretches(_ text: String) -> Bool {
        guard text.unicodeScalars.count == 1, let value = text.unicodeScalars.first?.value else { return false }
        return value == 0x2500 || value == 0x2501 || (0x2580...0x2588).contains(value)
    }

    /// Adds the shape of a character, or returns false when it has none here and needs a font.
    mutating func add(_ text: String, x: Int, y: Int, width: Int) -> Bool {
        guard text.unicodeScalars.count == 1, let value = text.unicodeScalars.first?.value else { return false }
        let w = SVGRenderer.cellWidth, h = SVGRenderer.cellHeight
        // Lines run through the middle of a pixel, so they are sharp at the image's own size.
        let midX = "\(x + 4).5", midY = "\(y + 9).5"
        let right = x + width, bottom = y + h
        switch value {
        case 0x2500: light += "M\(x) \(midY)H\(right)"
        case 0x2501: heavy += "M\(x) \(midY)H\(right)"
        case 0x2502: light += "M\(midX) \(y)V\(bottom)"
        case 0x2503: heavy += "M\(midX) \(y)V\(bottom)"
        case 0x250C: light += "M\(right) \(midY)H\(midX)V\(bottom)"
        case 0x2510: light += "M\(x) \(midY)H\(midX)V\(bottom)"
        case 0x2514: light += "M\(right) \(midY)H\(midX)V\(y)"
        case 0x2518: light += "M\(x) \(midY)H\(midX)V\(y)"
        case 0x251C: light += "M\(midX) \(y)V\(bottom)M\(midX) \(midY)H\(right)"
        case 0x2524: light += "M\(midX) \(y)V\(bottom)M\(midX) \(midY)H\(x)"
        case 0x252C: light += "M\(x) \(midY)H\(right)M\(midX) \(midY)V\(bottom)"
        case 0x2534: light += "M\(x) \(midY)H\(right)M\(midX) \(midY)V\(y)"
        case 0x253C: light += "M\(x) \(midY)H\(right)M\(midX) \(y)V\(bottom)"
        case 0x256D: light += "M\(right) \(midY)Q\(midX) \(midY) \(midX) \(y + 14)V\(bottom)"
        case 0x256E: light += "M\(x) \(midY)Q\(midX) \(midY) \(midX) \(y + 14)V\(bottom)"
        case 0x256F: light += "M\(x) \(midY)Q\(midX) \(midY) \(midX) \(y + 5)V\(y)"
        case 0x2570: light += "M\(right) \(midY)Q\(midX) \(midY) \(midX) \(y + 5)V\(y)"
        case 0x2580: filled += "M\(x) \(y)h\(width)v\(h / 2)h-\(width)z"
        case 0x2581...0x2588:
            let height = Self.eighths(Int(value - 0x2580) * h)
            filled += "M\(x) \(bottom)h\(width)v-\(height)h-\(width)z"
        case 0x2589...0x258F:
            let part = Self.eighths(Int(0x2590 - value) * w)
            filled += "M\(x) \(y)h\(part)v\(h)h-\(part)z"
        case 0x2590: filled += "M\(right) \(y)h-\(Self.eighths(4 * w))v\(h)h\(Self.eighths(4 * w))z"
        default: return false
        }
        return true
    }

    /// `count` eighths as a decimal number.
    private static func eighths(_ count: Int) -> String {
        "\(count / 8)" + ["", ".125", ".25", ".375", ".5", ".625", ".75", ".875"][count % 8]
    }
}

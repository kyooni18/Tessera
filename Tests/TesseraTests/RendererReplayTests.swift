import FuzzSupport
import Testing
@testable import Tessera
@testable import TesseraTerminal

/// Replays the renderer's bytes through a small terminal, which must then show the frame.
@Suite struct RendererReplayTests {
    /// Only what the renderer writes: cursor moves, erasing, pen changes, links, a scroll region, and deleted or inserted
    /// lines. Anything else is a failure.
    struct Terminal {
        var columns: Int, rows: Int
        /// How sequences are drawn: in the columns Tessera counts, in one, or as Apple Terminal does, part by part.
        enum Sequences: CaseIterable { case whole, narrow, parts }
        var sequences: Sequences
        var cells: [TerminalCell]
        var row = 0, column = 0
        var pen = CellStyle.plain
        var region: Range<Int>
        var failure: String?

        init(columns: Int, rows: Int, sequences: Sequences) {
            (self.columns, self.rows, self.sequences) = (columns, rows, sequences)
            // What a shell left on the screen.
            cells = Array(repeating: TerminalCell("#"), count: columns * rows)
            region = 0..<rows
        }

        mutating func write(_ bytes: String) {
            var rest = Substring(bytes).unicodeScalars
            while let scalar = rest.first {
                if scalar != "\u{1B}" {
                    let text = rest.prefix { $0 != "\u{1B}" }
                    rest = rest.dropFirst(text.count)
                    for character in String(text) { put(character) }
                } else if rest.dropFirst().first == "]" {
                    let text = rest.dropFirst(2).prefix { $0 != "\u{1B}" }
                    rest = rest.dropFirst(text.count + 4)
                    let parts = String(text).split(separator: ";", maxSplits: 2, omittingEmptySubsequences: false)
                    if parts.count != 3 || parts[0] != "8" { failure = "unknown OSC \(text)" }
                    pen.link = parts.last.flatMap { $0.isEmpty ? nil : String($0) }
                } else {
                    let parameters = rest.dropFirst(2).prefix { !(0x40...0x7E).contains($0.value) }
                    let final = rest.dropFirst(2 + parameters.count).first
                    rest = rest.dropFirst(3 + parameters.count)
                    control(String(parameters), final.map(Character.init) ?? "?")
                }
            }
        }

        private mutating func put(_ character: Character) {
            let isSequence = character.unicodeScalars.count > 1 && !character.unicodeScalars.dropFirst().allSatisfy(TextSafety.isMark)
            let size = isSequence && sequences == .narrow ? 1 : ScreenText.columns(of: character)
            guard row < rows, column + size <= columns else { return failure = "text outside the screen" }
            let index = row * columns + column
            if cells[index].text.isEmpty { cells[index - 1].text = " " }
            if column + size < columns, cells[index + size].text.isEmpty { cells[index + size].text = " " }
            cells[index] = TerminalCell(String(character), pen)
            if size == 2 { cells[index + 1] = TerminalCell("", pen) }
            column += size
            guard isSequence, sequences == .parts else { return }
            // Apple Terminal goes on with the other parts over the next cells: a joiner takes one, an emoji two.
            for scalar in character.unicodeScalars.dropFirst() where !TextSafety.isMark(scalar) {
                for _ in 0..<(TextSafety.isHidden(scalar) ? 1 : 2) where column < columns {
                    let index = row * columns + column
                    if column + 1 < columns, cells[index + 1].text.isEmpty { cells[index + 1].text = " " }
                    cells[index] = TerminalCell("?", pen)
                    column += 1
                }
            }
        }

        private mutating func control(_ text: String, _ final: Character) {
            let numbers = text.split(separator: ";").map { Int($0) ?? 0 }
            // An erased cell takes the pen's background, as in terminals with "background colour erase".
            let blank = Array(repeating: TerminalCell(" ", CellStyle(background: pen.background)), count: columns)
            switch final {
            case "h", "l", "q": break
            case "H": (row, column) = ((numbers.first ?? 1) - 1, (numbers.last ?? 1) - 1)
            case "J": cells = (0..<rows).flatMap { _ in blank }
            case "m": pen = Self.style(text, link: pen.link)
            case "r":
                region = numbers.isEmpty ? 0..<rows : (numbers[0] - 1)..<numbers[1]
                if region.count < 2 { failure = "a scroll region of \(region)" }
                (row, column) = (0, 0)
            case "M", "L":
                guard region.contains(row), numbers[0] <= region.upperBound - row else { return failure = "lines moved outside the region" }
                let last = region.upperBound - 1
                for _ in 0..<numbers[0] {
                    let (gone, new) = final == "M" ? (row, last) : (last, row)
                    cells.removeSubrange((gone * columns)..<((gone + 1) * columns))
                    cells.insert(contentsOf: blank, at: new * columns)
                }
            default: failure = "unknown sequence \(text)\(final)"
            }
        }

        private static func style(_ text: String, link: String?) -> CellStyle {
            var style = CellStyle(link: link)
            var codes = text.split(separator: ";")[...]
            while let code = codes.popFirst() {
                switch code {
                case "0": break
                case "1": style.attributes.insert(.bold)
                case "4": style.attributes.insert(.underline)
                case "7": style.attributes.insert(.reverse)
                default:
                    let values = codes.dropFirst().prefix(3).compactMap { UInt8($0) }
                    let color = TerminalColor.rgb(RGB(values[0], values[1], values[2]))
                    if code == "38" { style.foreground = color } else { style.background = color }
                    codes = codes.dropFirst(4)
                }
            }
            return style
        }

        /// The first cell that is not as `frame` has it.
        func difference(from frame: TerminalFrame) -> String? {
            if let failure { return failure }
            if region != 0..<rows { return "the scroll region stays \(region)" }
            for index in cells.indices where !frame.cells[index].text.isEmpty && cells[index] != frame.cells[index] {
                return "row \(index / columns) column \(index % columns) shows \(cells[index]) for \(frame.cells[index])"
            }
            return nil
        }
    }

    private static let words = ["a", "bc", "def ", " ", "   ", "한글", "漢", "🚀", "❤️", "👨‍👩‍👧", "🇰🇷", "1️⃣", "e\u{301}", "│", "\u{202E}", "\t"]
    private static let styles: [ScreenLine.Style] = [
        .plain, .bold, .selected, .init(.accent, underline: true, link: "https://example.com"), .init(.error, on: .code),
    ]

    private static func line(_ random: inout Fuzz.Random) -> [ScreenLine] {
        (0..<random.int(0...6)).map { _ in ScreenLine(random.pick(words) + random.pick(words), random.pick(styles)) }
    }

    /// Each element is one step of a screen with a page, a rail and an input line: mostly scrolling, sometimes an edit.
    @Test func bytesShowTheFrame() {
        var saved = 0
        let report = Fuzz.run("replay", cases: 400, generate: { random in (0..<random.int(1...12)).map { _ in random.next() } }) { steps, random in
            let width = random.int(1...30), height = random.int(1...14), rail = random.pick([0, 0, 5])
            var page = (0..<40).map { _ in Self.line(&random) }
            var top = 10, input = ""
            var renderer = TerminalRenderer(colorDepth: .trueColor), plain = renderer
            plain.movesRows = false
            var terminals = Terminal.Sequences.allCases.map { Terminal(columns: width, rows: height, sequences: $0) }
            for step in steps {
                var random = Fuzz.Random(seed: step)
                switch random.int(0...9) {
                case 0: page[random.int(0...39)] = Self.line(&random)
                case 1: input += random.pick(Self.words)
                case 2: page.shuffle(using: &random)
                case 3: page.insert(Self.line(&random), at: random.int(0...39))
                default: top = max(0, min(30, top + random.int(-4...4)))
                }
                var canvas = ScreenCanvas(width: width, height: height)
                for row in 0..<height {
                    if rail > 0 { canvas.write(row % 3 == 0 ? "● 한" : "○ ab", row: row, column: 0, style: .muted, maxWidth: rail) }
                    var column = rail
                    for span in row == height - 1 ? [ScreenLine("> " + input)] : page[top + row] {
                        canvas.write(span.text, row: row, column: column, style: span.style)
                        column += ScreenText.columns(of: span.text)
                    }
                }
                let frame = Theme.dark.frame(of: canvas, monochrome: true)
                let bytes = renderer.render(frame, cursor: nil), old = plain.render(frame, cursor: nil)
                if bytes.utf8.count > old.utf8.count { return "moving rows took \(bytes.utf8.count) bytes, not \(old.utf8.count)" }
                saved += old.utf8.count - bytes.utf8.count
                for index in terminals.indices {
                    terminals[index].write(bytes)
                    if let difference = terminals[index].difference(from: frame) { return difference }
                }
            }
            return nil
        }
        #expect(report == nil, "\(report ?? "")")
        #expect(saved > 0, "no rows were moved")
    }

    @Test func scrollingAPageWritesOnlyItsNewRow() {
        func frame(from top: Int) -> TerminalFrame {
            var canvas = ScreenCanvas(width: 100, height: 40)
            for row in 1..<39 { canvas.write("Line \(top + row): " + String(repeating: "text \((top + row) * 7919) ", count: 6), row: row, column: 0) }
            return Theme.dark.frame(of: canvas)
        }
        for distance in [1, -1, 3] {
            var renderer = TerminalRenderer(colorDepth: .trueColor), plain = renderer
            plain.movesRows = false
            _ = (renderer.render(frame(from: 100), cursor: nil), plain.render(frame(from: 100), cursor: nil))
            let next = frame(from: 100 + distance)
            let bytes = renderer.render(next, cursor: nil).utf8.count
            #expect(bytes < 200 * abs(distance) && bytes * 5 < plain.render(next, cursor: nil).utf8.count)
        }
    }
}

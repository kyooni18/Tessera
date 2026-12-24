import FuzzSupport
import Testing
@testable import Tessera
@testable import TesseraTerminal

/// Random Unicode and Markdown into wrapping, table layout, drawing and selection. See `Fuzz` for how to run it longer.
@Suite struct LayoutFuzzTests {
    private static let atoms = [
        "a", "b", "word", "longerword", " ", " ", " ", "\n", "\n", "\r\n", "\r", "\t", "안", "녕", "漢", "ａ", "\u{1100}", "\u{1161}",
        "\u{115F}", "🚀", "👨", "\u{200D}", "\u{FE0F}", "\u{FE0E}", "🏽", "❤", "1", "\u{20E3}", "🇰", "🇷", "🏴", "\u{E0067}", "\u{E007F}",
        "\u{301}", "\u{300}\u{300}\u{300}\u{300}\u{300}", "\u{600}", "\u{94D}", "क", "ا", "\u{200C}", "\u{202E}", "\u{2066}", "\u{2069}",
        "\u{200B}", "\u{2060}", "\u{FEFF}", "\u{AD}", "\u{2028}", "\u{1B}", "\u{0}", "\u{9B}", "\u{7F}", "\u{A0}", "\u{3000}", "\u{FFFD}",
        "|", "|", "|", " | ", "|---|", "---", ":", "-", "=", "#", "## ", "- ", "- [x] ", "> ", "1. ", "```", "~~~", "`", "**", "*", "_",
        "~~", "[", "](", ")", "<", ">", "<br>", "http://", "\\", ".", ",",
    ]

    private static func text(_ random: inout Fuzz.Random) -> [String] {
        var parts: [String] = []
        for _ in 0..<random.int(0...40) {
            if random.chance(20) {
                parts.append(String(Unicode.Scalar(UInt32(random.int(0...0x10FFFF))) ?? "x"))
            } else {
                parts.append(random.pick(atoms))
            }
        }
        return parts
    }

    /// Text shaped like a table, with the flaws a model's table has.
    private static func table(_ random: inout Fuzz.Random) -> [String] {
        let columns = random.int(1...6)
        func row() -> String {
            var line = random.chance(8) ? "" : "|"
            for _ in 0..<max(0, columns + (random.chance(6) ? random.int(-2...2) : 0)) {
                var cell = ""
                for _ in 0..<random.int(0...5) {
                    let atom = random.pick(atoms)
                    if !atom.contains("\n") && !atom.contains("\r") { cell += atom }
                }
                line += " " + cell + " |"
            }
            return line
        }
        var parts = [row() + "\n", "|" + (0..<columns).map { _ in random.pick(["---", ":--", "--:", ":-:", "-"]) }.joined(separator: "|") + "|\n"]
        for _ in 0..<random.int(0...5) { parts.append(row() + "\n") }
        // A streamed reply stops anywhere.
        if random.chance(3) { parts.append(String(row().prefix(random.int(0...20)))) }
        return parts
    }

    private static func width(_ random: inout Fuzz.Random) -> Int {
        random.chance(3) ? random.int(-1...4) : random.int(5...60)
    }

    private static func columns(_ spans: [ScreenLine]) -> Int { spans.reduce(0) { $0 + ScreenText.columns(of: $1.text) } }

    @Test func wrappingKeepsItsWidthAndItsText() {
        let report = Fuzz.run("wrap", cases: 1500, generate: Self.text) { parts, random in
            let text = parts.joined(), width = Self.width(&random)
            if ScreenText.columns(of: ScreenText.fit(text, width)) > max(0, width) { return "fit \(width) is too wide" }
            let rows = ScreenText.wrap(text, width: width)
            if width <= 0 { return rows.isEmpty ? nil : "rows at width \(width)" }
            for row in rows where ScreenText.columns(of: row) > width && row.count > 1 {
                return "wrap \(width) made a row too wide: \(String(reflecting: row))"
            }
            func words(_ value: String) -> [Unicode.Scalar] {
                value.unicodeScalars.filter { $0 != " " && $0 != "\n" && $0 != "\r" }
            }
            if words(rows.joined()) != words(text) { return "wrap \(width) lost text: \(rows)" }
            if let row = rows.first(where: { $0.contains("\n") || $0.contains("\r\n") }) { return "a row holds a line break: \(String(reflecting: row))" }
            return nil
        }
        #expect(report == nil, "\(report ?? "")")
    }

    private static func checkMarkdown(_ text: String, width: Int) -> String? {
        for row in Markdown.sessionRows(text, width: width) where columns(row) > max(0, width) {
            return "width \(width) row is \(columns(row)): \(String(reflecting: row.map(\.text).joined()))"
        }
        return nil
    }

    @Test func markdownRowsStayInsideTheWidth() {
        let report = Fuzz.run("markdown", cases: 1000, generate: Self.text) { parts, random in
            Self.checkMarkdown(parts.joined(), width: Self.width(&random))
        }
        #expect(report == nil, "\(report ?? "")")
    }

    @Test func tablesStayInsideTheWidthAndSurviveWrapping() {
        let report = Fuzz.run("table", cases: 800, generate: Self.table) { parts, random in
            let text = parts.joined(), width = Self.width(&random)
            if let report = Self.checkMarkdown(text, width: width) { return report }
            let source = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard source.count >= 2 else { return nil }
            let table = MarkdownTable(header: source[0], separator: source[1], rows: Array(source.dropFirst(2)), isOpen: true)
            for line in table.lines(width: width) {
                if Self.columns(line.spans) > max(1, width) { return "table \(width) row is too wide: \(String(reflecting: line.text))" }
                if width > 0, Markdown.wrap(line, width: width).count != 1 { return "table \(width) row wraps: \(String(reflecting: line.text))" }
            }
            return nil
        }
        #expect(report == nil, "\(report ?? "")")
    }

    /// A reply that grows chunk by chunk, or is edited, is laid out from its earlier version as it is from nothing.
    @Test func continuedMarkdownIsLaidOutAsIfNew() {
        func document(_ random: inout Fuzz.Random) -> [String] {
            (0..<random.int(1...6)).flatMap { _ in
                let block = random.chance(3) ? Self.table(&random) : Self.text(&random)
                return block + [random.pick(["\n", "\n\n", "\n```\n", "\na\nb\n\nc\n", "a|b\n---\nc|d\n", "\r", "\r\n"])]
            }
        }
        var continued = 0
        let report = Fuzz.run("continued", cases: 500, generate: document) { parts, random in
            let width = Self.width(&random)
            var layout: MarkdownLayout?
            func check(_ text: String) -> String? {
                if layout?.sharedCheckpoints(with: text) != nil { continued += 1 }
                let next = MarkdownLayout(text, width: width, after: layout), new = MarkdownLayout(text, width: width)
                if next.lines != new.lines { return "lines at width \(width) of \(String(reflecting: text))" }
                // Rows are not always asked for, and then an even earlier version's are reused.
                if !random.chance(3), next.rows != new.rows { return "rows at width \(width) of \(String(reflecting: text))" }
                layout = next
                return nil
            }
            var end = 0
            while end < parts.count {
                end = min(parts.count, end + random.int(1...12))
                if let failure = check(parts[..<end].joined()) { return failure }
            }
            for _ in 0..<3 where !parts.isEmpty {
                var edited = parts
                edited[random.int(0...(parts.count - 1))] = random.pick(Self.atoms)
                if let failure = check(edited.joined()) { return failure }
            }
            return nil
        }
        #expect(report == nil, "\(report ?? "")")
        #expect(continued > 100, "the inputs are too short to continue from an earlier version")
    }

    /// The shortcuts for lines that fit and for text without markup give what the long way gives.
    @Test func markdownShortcutsAgree() {
        let report = Fuzz.run("shortcuts", cases: 800, generate: Self.text) { parts, random in
            let text = parts.joined(), width = max(1, Self.width(&random))
            if Markdown.inline(text) != Markdown.inline(Array(text), base: .plain) { return "inline" }
            for line in Markdown.lines(text, width: width) {
                if let row = Markdown.unbrokenRow(line, width: width), Markdown.brokenRows(line, width: width) != [row] { return "wrap \(line)" }
            }
            return nil
        }
        #expect(report == nil, "\(report ?? "")")
    }

    /// A theme looks colours up once for a run of cells, which must give what each role gives on its own.
    @Test func aRunOfCellsIsThemedAsEachCell() {
        let styles: [ScreenLine.Style] = [.plain, .bold, .selected, .muted, .init(.accent, underline: true, link: "https://example.com")]
        let report = Fuzz.run("theme", cases: 200, generate: { random in (0..<random.int(1...20)).map { _ in random.int(0...4) } }) { picks, random in
            var canvas = ScreenCanvas(width: picks.count, height: 1)
            for (column, pick) in picks.enumerated() { canvas.write("x", row: 0, column: column, style: styles[pick]) }
            let monochrome = random.chance(2)
            let frame = Theme.dark.frame(of: canvas, monochrome: monochrome)
            for (column, pick) in picks.enumerated() {
                var alone = ScreenCanvas(width: 1, height: 1)
                alone.write("x", row: 0, column: 0, style: styles[pick])
                if frame[0, column] != Theme.dark.frame(of: alone, monochrome: monochrome)[0, 0] { return "column \(column) of \(picks)" }
            }
            return nil
        }
        #expect(report == nil, "\(report ?? "")")
    }

    /// Every wide character keeps its two cells, and no cell holds something that would act on the terminal or hide.
    private static func flaw(in canvas: ScreenCanvas) -> String? {
        for row in 0..<canvas.height {
            var column = 0
            while column < canvas.width {
                let text = canvas[row, column].text
                if text.isEmpty { return "continuation without a wide character at \(row),\(column)" }
                for scalar in text.unicodeScalars where TextSafety.isControl(scalar) || (0x202A...0x202E).contains(scalar.value)
                    || (0x2066...0x2069).contains(scalar.value) || scalar.value == 0x200E || scalar.value == 0x200F {
                    return "control \(scalar.value) at \(row),\(column)"
                }
                if TextSafety.parts(of: text.unicodeScalars) != nil { return "hidden character in \(String(reflecting: text))" }
                let wide = column + 1 < canvas.width && canvas[row, column + 1].text.isEmpty
                // A lone vowel or final consonant sits on a circle, which Swift does not count as one character.
                let columns = ScreenText.columns(of: text.first == "◌" && text.count > 1 ? String(text.dropFirst()) : text)
                if columns != (wide ? 2 : 1) {
                    return "\(String(reflecting: text)) takes \(columns) columns in \(wide ? 2 : 1) cells at \(row),\(column)"
                }
                column += wide ? 2 : 1
            }
        }
        return nil
    }

    private static func coordinate(_ random: inout Fuzz.Random, _ limit: Int) -> Int {
        random.chance(10) ? random.pick([Int.min, Int.max, -1, limit]) : random.int(-2...(limit + 2))
    }

    @Test func drawingAndSelectionKeepTheGrid() {
        let report = Fuzz.run("canvas", cases: 600, generate: Self.text) { parts, random in
            var canvas = ScreenCanvas(width: random.int(0...20), height: random.int(0...4))
            var other = ScreenCanvas(width: random.int(0...20), height: canvas.height)
            let style = ScreenLine.Style(.accent, on: .code, underline: true, link: "http://a/\u{202E}")
            for _ in 0..<random.int(1...10) {
                let start = random.int(0...parts.count)
                let text = parts[start..<random.int(start...parts.count)].joined()
                let row = Self.coordinate(&random, canvas.height), column = Self.coordinate(&random, canvas.width)
                let extent = Self.coordinate(&random, canvas.width)
                switch random.int(0...5) {
                case 0: canvas.fill(row: row, column: column, width: extent, style: style)
                case 1: other.write(text, row: row, column: column)
                case 2:
                    let top = Self.coordinate(&random, canvas.height)
                    canvas.place(other, column: column, lines: min(top, row)..<max(top, row), columns: extent)
                case 3: canvas.restyle(row: row, columns: min(column, extent)..<max(column, extent)) { $0.isBold = true }
                default: canvas.write(text, row: row, column: column, style: style, maxWidth: random.chance(2) ? extent : nil)
                }
                if let flaw = Self.flaw(in: canvas) ?? Self.flaw(in: other) { return flaw }
            }
            let anchor = ScreenSelection.Point(row: Self.coordinate(&random, canvas.height), column: Self.coordinate(&random, canvas.width))
            let head = ScreenSelection.Point(row: Self.coordinate(&random, canvas.height), column: Self.coordinate(&random, canvas.width))
            for selection in [ScreenSelection(anchor: anchor, head: head), .word(at: anchor, in: canvas), .line(anchor.row, in: canvas)] {
                _ = selection.text(in: canvas)
                var marked = canvas
                selection.highlight(&marked)
                if let flaw = Self.flaw(in: marked) { return "highlight: " + flaw }
            }
            let frame = Theme.dark.frame(of: canvas)
            _ = SVGRenderer(theme: .dark).render(frame)
            return nil
        }
        #expect(report == nil, "\(report ?? "")")
    }

    /// Selecting a whole row gives back what was written, whatever is drawn in its place.
    @Test func copyingAWrittenRowGivesItsText() {
        let report = Fuzz.run("copy", cases: 1000, generate: Self.text) { parts, _ in
            var text = parts.joined().filter { $0 != "\n" && $0 != "\r\n" && $0 != "\r" }
            let width = ScreenText.columns(of: text) + 2
            var canvas = ScreenCanvas(width: width, height: 1)
            canvas.write(text, row: 0, column: 0)
            while text.unicodeScalars.last == " " || text.unicodeScalars.last == "\u{A0}" { text.unicodeScalars.removeLast() }
            let copied = ScreenSelection(anchor: .init(row: 0, column: 0), head: .init(row: 0, column: width - 1)).text(in: canvas)
            // Scalar by scalar: `==` on strings would accept another spelling of the same text.
            return Array(copied.unicodeScalars) == Array(text.unicodeScalars) ? nil : "copied \(String(reflecting: copied))"
        }
        #expect(report == nil, "\(report ?? "")")
    }
}

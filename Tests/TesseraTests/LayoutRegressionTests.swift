import Testing
@testable import Tessera
@testable import TesseraTerminal

/// Inputs the fuzzer found.
@Suite struct LayoutRegressionTests {
    @Test func carriageReturnLineFeedEndsALine() {
        #expect(ScreenText.wrap("a\r\nb", width: 10) == ["a", "b"])
        #expect(Markdown.lines("# a\r\nb\r\n", width: 10).map(\.text) == ["◆ a", "b", ""])
    }

    @Test func narrowRowsTakeOneEllipsis() {
        for row in Markdown.sessionRows("🇷 🇷", width: 1) {
            #expect(row.reduce(0) { $0 + ScreenText.columns(of: $1.text) } <= 1)
        }
    }

    @Test func aTableNarrowerThanItsRulesIsStacked() {
        for width in -1...4 {
            for line in Markdown.lines("|a|b|\n|-|-|\n|c|d|", width: width) {
                #expect(ScreenText.columns(of: line.text) <= max(1, width))
            }
        }
    }

    @Test(arguments: ["\u{200C}\u{1F3FD}", "\u{A802}\u{200C}"]) func whatIsDrawnDecidesItsCells(text: String) {
        var canvas = ScreenCanvas(width: 6, height: 1)
        canvas.write(text + ":", row: 0, column: 0)
        let frame = Theme.dark.frame(of: canvas)
        for column in 0..<6 where !canvas[0, column].text.isEmpty {
            let drawn = canvas[0, column].text
            let cells = column + 1 < 6 && canvas[0, column + 1].text.isEmpty ? 2 : 1
            #expect(ScreenText.columns(of: drawn) == cells)
            #expect(TextSafety.cell(frame[0, column].text) == drawn)
        }
    }

    @Test func copyingKeepsNoBlankAfterAPrefixMark() {
        var canvas = ScreenCanvas(width: 4, height: 1)
        canvas.write("\u{600}", row: 0, column: 0)
        let all = ScreenSelection(anchor: .init(row: 0, column: 0), head: .init(row: 0, column: 3))
        #expect(Array(all.text(in: canvas).unicodeScalars) == ["\u{600}"])
    }

    @Test func extremeCoordinatesAndWidthsDoNotOverflow() {
        var canvas = ScreenCanvas(width: 4, height: 2)
        canvas.write("abcd", row: 0, column: 1, maxWidth: .max)
        canvas.write("abcd", row: 1, column: .min, maxWidth: .min)
        let selection = ScreenSelection(anchor: .init(row: .min, column: .min), head: .init(row: .max, column: .max))
        #expect(selection.text(in: canvas) == " abc\n")
        selection.highlight(&canvas)
    }
}

import Foundation
import Testing
@testable import Tessera

@Suite struct MarkdownTableTests {
    private func rows(_ content: String, _ width: Int = 80) -> [String] {
        Markdown.sessionRows(content, width: width).map { $0.map(\.text).joined() }
    }

    /// The screen column of every column rule in a row.
    private func rules(_ row: String) -> [Int] {
        var column = 0
        var found: [Int] = []
        for character in row {
            if "│┼".contains(character) { found.append(column) }
            column += ScreenText.columns(of: character)
        }
        return found
    }

    @Test func columnsLineUpAndAlign() {
        #expect(rows("| 이름 | Mid | Count |\n|:--|:-:|--:|\n| 한글 🚀 | x | 7 |\n| a | wide | 1234 |") == [
            "이름    │ Mid  │ Count",
            "────────┼──────┼──────",
            "한글 🚀 │  x   │     7",
            "a       │ wide │  1234",
        ])
    }

    @Test func markupIsMeasuredAsDrawn() {
        let table = Markdown.sessionRows("| a | b |\n|-|-|\n| **bold** `x|y` | \\| |\n| [s](https://a.example) | z |", width: 80)
        let text = table.map { $0.map(\.text).joined() }
        #expect(text[2] == "bold x|y              │ |")
        #expect(text[3] == "s (https://a.example) │ z")
        #expect(table[2].first?.style.isBold == true)
        #expect(table[3].first?.style.link == "https://a.example")
    }

    @Test func malformedRowsKeepTheirText() {
        #expect(rows("| a | b |\n|---|---|\n|| x |\n| y |\n| 1 | 2 | 3 |\n| p | |") == [
            "a │ b", "──┼──────", "  │ x", "y │ ", "1 │ 2 | 3", "p │ ",
        ])
        #expect(rows("| a |\n|---|\n| x<br>y |") == ["a", "─", "x", "y"])
    }

    @Test func wideTablesWrapInsideCellsOrStack() {
        let source = "| Key | Meaning |\n|---|---|\n| width | 터미널 열의 개수를 세어 표를 맞춥니다 and wraps |"
        let grid = rows(source, 30)
        #expect(grid.count > 3)
        #expect(grid.allSatisfy { rules($0) == [6] })
        #expect(rows("| A | B | C |\n|---|---|---|\n| one long value | two long value | three long |", 20) == [
            "A: one long value", "B: two long value", "C: three long",
        ])
    }

    @Test func noRowIsWiderThanTheScreenAndWrappingKeepsRows() {
        let source = "| 이름 | `code` | [link](https://example.com/a/b) | \u{301}x |\n|:-:|--:|---|---|\n"
            + "| 👩‍👩‍👧 가나다라마바사 | `a|b` | \\*\u{301}끝 ❤️ | \u{202E}abc |\n| | averyveryverylongword | | \u{301} |"
        for width in 1...90 {
            for line in Markdown.lines(source, width: width) {
                #expect(ScreenText.columns(of: line.text) <= width)
                #expect(Markdown.wrap(line, width: width).map { $0.map(\.text).joined() } == [line.text])
            }
        }
    }

    @Test func streamedTableOnlyWidens() {
        let source = "| Name | State | n |\n|:-----|:-:|--:|\n| **굵은 글** | `a | b` | 1 |\n| x | ok | 22 |\n| last | **done** | 333 |"
        let separator = source.range(of: "\n|")!.upperBound
        var previous = [0, 0]
        for end in source.indices[separator...] {
            // A text that ends in a line break has an empty row after the table.
            let table = rows(String(source[..<end])).filter { !$0.isEmpty }
            let now = rules(table[0])
            #expect(now.count == 2)
            #expect(zip(previous, now).allSatisfy { $0 <= $1 })
            #expect(table.allSatisfy { rules($0) == now })
            previous = now
        }
    }

    @Test func tableEndsBeforeAnotherBlock() {
        #expect(rows("| a | b |\n|---|---|\n| 1 | 2 |\n# x | y").last == "◆ x | y")
        #expect(rows("a | b\nplain") == ["a | b", "plain"])
    }
}

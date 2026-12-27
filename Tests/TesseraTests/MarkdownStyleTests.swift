import Foundation
import Testing
@testable import Tessera

@Suite struct MarkdownStyleTests {
    @Test func markdownSpansCarryTheirStyles() {
        let rows = Markdown.sessionRows("# Title\n**bold** `code` [site](https://a.example)\n```swift\nlet x = 1\n```", width: 60)
        let spans = rows.flatMap { $0 }
        func style(of text: String) -> ScreenLine.Style? { spans.first { $0.text == text }?.style }

        #expect(style(of: "Title")?.foreground == .heading)
        #expect(style(of: "bold")?.isBold == true)
        #expect(style(of: "code")?.background == .code)
        #expect(style(of: "site")?.link == "https://a.example")
        #expect(style(of: "let")?.foreground == .keyword)
        #expect(style(of: "1")?.foreground == .number)
        #expect(style(of: "1")?.background == .code)
        // The text reads as before styles were added.
        #expect(rows[1].map(\.text).joined() == "bold code site (https://a.example)")
    }

    @Test func fencedCodeWrapsWholeWordsWithTheSourceIndent() {
        let code = "    return sum(item.price * item.count) for item in 항목들 where 항목.수량 > 0 🧾"
        let openBlock = "```swift\n" + code
        let rows = Markdown.sessionRows(openBlock + "\n```", width: 49)
        #expect(rows == Markdown.sessionRows(openBlock, width: 49))
        #expect(rows.dropFirst().dropLast().map { trimPanel($0) } == [
            "    return sum(item.price * item.count) for",
            "    item in 항목들 where 항목.수량 > 0 🧾",
        ])
        #expect(rows.flatMap { $0 }.contains { $0.style.foreground == .keyword })
        #expect(copy(rows, width: 49, from: .init(row: 1, column: 2), to: .init(row: 2, column: 45)) == code)

        let narrow = Markdown.sessionRows("```swift\n 한🧾끝X", width: 1)
        #expect(narrow.allSatisfy { ScreenText.columns(of: $0.map(\.text).joined()) <= 1 })
        #expect(copy(narrow, width: 1, from: .init(row: 1, column: 0),
                     to: .init(row: narrow.count - 2, column: 0)) == " 한🧾끝X")
    }

    @Test func longURLsWrapAtSeparatorsAndCopyAsOneLink() {
        let target = "https://example.com/docs/pricing/very/long/path/segments/할인/계산?first=alpha&second=beta&third=gamma&fourth=delta"
        let rows = Markdown.sessionRows("<" + target + ">", width: 60)
        let text = rows.map { $0.map(\.text).joined() }
        #expect(text == [
            "https://example.com/docs/pricing/very/long/path/segments/",
            "할인/계산?first=alpha&second=beta&third=gamma&fourth=delta",
        ])
        #expect(rows.flatMap { $0 }.allSatisfy {
            $0.style.link == target && $0.style.foreground == .link && $0.style.isUnderlined
        })
        #expect(copy(rows, width: 60, from: .init(row: 0, column: 0), to: .init(row: 1, column: 59)) == target)

        let bare = Markdown.sessionRows(target, width: 60)
        #expect(bare.map { $0.map(\.text).joined() } == text)
        let displayTarget = Markdown.sessionRows("[가격](" + target + ")", width: 60)
        #expect(displayTarget.contains { $0.map(\.text).joined().hasSuffix("segments/") })
        let streaming = Markdown.sessionRows("<" + target, width: 60)
        #expect(streaming.map { $0.map(\.text).joined() } == ["<" + text[0], text[1]])

        let shortTarget = "https://x/한🧾끝"
        let narrow = Markdown.sessionRows("<" + shortTarget + ">", width: 1)
        #expect(narrow.allSatisfy { ScreenText.columns(of: $0.map(\.text).joined()) == 1 })
        #expect(copy(narrow, width: 1, from: .init(row: 0, column: 0),
                     to: .init(row: narrow.count - 1, column: 0)) == shortTarget)
    }

    private func trimPanel(_ spans: [ScreenLine]) -> String {
        var text = String(spans.map(\.text).joined().dropFirst(2)).replacingOccurrences(of: "\u{a0}", with: " ")
        while text.last == " " { text.removeLast() }
        return text
    }

    private func copy(_ rows: [[ScreenLine]], width: Int, from: ScreenSelection.Point, to: ScreenSelection.Point) -> String {
        var canvas = ScreenCanvas(width: width, height: rows.count)
        for (row, spans) in rows.enumerated() {
            var column = 0
            for span in spans {
                canvas.write(span.text, row: row, column: column, style: span.style)
                column += ScreenText.columns(of: span.text)
            }
        }
        return ScreenSelection(anchor: from, head: to).text(in: canvas)
    }
}

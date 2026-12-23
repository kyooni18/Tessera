import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import Testing
@testable import TesseraTerminal

@Suite struct SVGRendererTests {
    private let renderer = SVGRenderer(foreground: RGB(0x11, 0x11, 0x11), background: RGB(0xEE, 0xEE, 0xEE), title: "a <b> & \"c\"")

    private func frame(_ cells: [TerminalCell]) -> TerminalFrame {
        var frame = TerminalFrame(columns: cells.count, rows: 1)
        frame.cells = cells
        return frame
    }

    /// The start tags of one element, with their attributes, from a strict XML parse.
    private func elements(_ name: String, in svg: String) throws -> [[String: String]] {
        final class Collector: NSObject, XMLParserDelegate {
            var found: [(String, [String: String])] = []
            func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?,
                        attributes: [String: String]) {
                found.append((elementName, attributes))
            }
        }
        let collector = Collector()
        let parser = XMLParser(data: Data(svg.utf8))
        parser.delegate = collector
        try #require(parser.parse(), "\(String(describing: parser.parserError))")
        return collector.found.filter { $0.0 == name }.map(\.1)
    }

    @Test func escapesTextAndDropsIllegalCharacters() throws {
        let svg = renderer.render(frame(["<", "&", "\"", ">", "\u{1B}", "\u{FFFF}", "a\u{0}", "]"].map { TerminalCell($0) }))
        #expect(svg.contains(">&lt;&amp;&quot;&gt;</text>"))
        #expect(svg.contains(">a]</text>"))
        #expect(svg.contains("<title>a &lt;b&gt; &amp; &quot;c&quot;</title>"))
        #expect(try elements("text", in: svg).count == 2)
    }

    @Test func linksOnlySafeSchemes() throws {
        let links = ["https://a.example/?x=1&y=\"2\"", "MAILTO:a@b.example", "javascript:alert(1)", "java\nscript:alert(1)",
                     "data:text/html,x", " https://a.example", "file:///etc/passwd", "relative"]
        let svg = renderer.render(frame(links.map { TerminalCell("x", CellStyle(link: $0)) }))
        #expect(try elements("a", in: svg).compactMap { $0["href"] } == Array(links.prefix(2)))
        // A refused link keeps its text.
        #expect(svg.components(separatedBy: "x</text>").count - 1 == 3)
        #expect(svg.contains(">xxxxxx</text>"))
    }

    @Test func wideCharactersKeepTheGrid() throws {
        let svg = renderer.render(frame(["a", "한", "", "b", "🚀", "", "c", "d"].map { TerminalCell($0) }))
        let texts = try elements("text", in: svg)
        // Wide characters are centred in their two cells; the others start at their own cell.
        #expect(texts.map { $0["x"] } == ["0", "18", "27", "45", "54 63"])
        #expect(texts.map { $0["text-anchor"] } == [nil, "middle", nil, "middle", nil])
    }

    @Test func reversesDefaultColours() throws {
        let svg = renderer.render(frame([TerminalCell("r", CellStyle(attributes: .reverse)), TerminalCell("n")]))
        #expect(try elements("rect", in: svg).map { $0["fill"] } == ["#eeeeee", "#111111"])
        #expect(try elements("text", in: svg).map { $0["fill"] } == ["#eeeeee", nil])
    }

    @Test func cursorCoversAWholeWideCharacter() throws {
        let wide = frame(["한", "", "b"].map { TerminalCell($0) })
        let block = try elements("rect", in: renderer.render(wide, cursor: TerminalCursor(row: 0, column: 1, shape: .block)))
        #expect(block.last?["x"] == "0" && block.last?["width"] == "18")
        let bar = try elements("rect", in: renderer.render(wide, cursor: TerminalCursor(row: 0, column: 2, shape: .bar)))
        #expect(bar.last?["x"] == "18" && bar.last?["width"] == "2")
        #expect(renderer.render(wide, cursor: TerminalCursor(row: 3, column: 0)) == renderer.render(wide))
    }

    @Test func drawsEveryAttributeAndEmptyFrames() throws {
        let all: TextAttributes = [.bold, .dim, .italic, .curlyUnderline, .strikethrough]
        let svg = renderer.render(frame([TerminalCell("x", CellStyle(foreground: .indexed(196), attributes: all))]))
        let text = try #require(try elements("text", in: svg).first)
        #expect(text["fill"] == "#ff0000" && text["font-weight"] == "bold" && text["font-style"] == "italic")
        #expect(try elements("path", in: svg).count == 2)
        #expect(try elements("g", in: svg).contains { $0["opacity"] != nil })
        #expect(try elements("svg", in: renderer.render(TerminalFrame(columns: 0, rows: 0))).count == 1)
    }
}

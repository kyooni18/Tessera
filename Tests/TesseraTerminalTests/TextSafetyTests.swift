import Testing
@testable import TesseraTerminal

@Suite struct TextSafetyTests {
    private func render(_ cells: [TerminalCell]) -> String {
        var frame = TerminalFrame(columns: cells.count, rows: 1)
        frame.cells = cells
        var renderer = TerminalRenderer(colorDepth: .none)
        return renderer.render(frame, cursor: nil)
    }

    /// A frame can be built without a canvas, so the renderers check cells themselves and keep each one to its width.
    @Test func framesNeverSendHiddenCharacters() {
        let cells = ["\u{202E}", "a\u{E0041}", "b", "한\u{200B}", ""].map { TerminalCell($0) }
        #expect(render(cells).contains("\u{FFFD}\u{FFFD}b  \u{1B}[1;4H\u{FFFD}"))
        var frame = TerminalFrame(columns: 5, rows: 1)
        frame.cells = cells
        let svg = SVGRenderer(foreground: RGB(0, 0, 0), background: RGB(255, 255, 255), title: "x\u{202E}y").render(frame)
        #expect(!svg.unicodeScalars.contains(where: TextSafety.isHidden))
        #expect(svg.contains("<title>x\u{FFFD}y</title>"))
    }

    @Test func linksEncodeHiddenCharacters() {
        let cell = TerminalCell("x", CellStyle(link: "https://a.example/\u{202E}b"))
        #expect(render([cell]).contains("]8;;https://a.example/%E2%80%AEb\u{1B}\\"))
        var frame = TerminalFrame(columns: 1, rows: 1)
        frame.cells = [cell]
        #expect(SVGRenderer(foreground: RGB(0, 0, 0), background: RGB(255, 255, 255)).render(frame).contains("example/%E2%80%AEb\""))
    }

    /// Terminals disagree about the width of emoji sequences, so the next cell is placed and not assumed.
    @Test func placesTheCellAfterAnEmojiSequence() {
        let out = render(["❤\u{FE0F}", "", "x"].map { TerminalCell($0) })
        #expect(out.contains("\u{1B}[1;1H❤\u{FE0F}\u{1B}[1;3Hx"))
        // The flag of Scotland, a joiner in Persian, a pictograph and a hexagram.
        for text in ["🏴\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}", "ی\u{200C}", "🖥", "䷀", "का"] {
            #expect(render([text, "x"].map { TerminalCell($0) }).contains("\(text)\u{1B}[1;2Hx"))
        }
        #expect(render(["한", "", "x"].map { TerminalCell($0) }).contains("한x"))
    }

    /// Apple Terminal draws a joined emoji part by part over the cells after it, though only the emoji changed.
    @Test func drawsTheCellsAgainThatAnEmojiSequenceLandsOn() {
        var frame = TerminalFrame(columns: 14, rows: 1)
        for (column, text) in ["한", "", "a", "b", "c", "d", "e", "f", "g", "h"].enumerated() { frame[0, column].text = text }
        var renderer = TerminalRenderer(colorDepth: .none)
        _ = renderer.render(frame, cursor: nil)
        frame[0, 0].text = "👨‍👩‍👧"
        #expect(renderer.render(frame, cursor: nil).contains("\u{1B}[1;1H👨‍👩‍👧\u{1B}[1;3Habcdef\u{1B}"))
        frame[0, 0].text = "漢"
        #expect(!renderer.render(frame, cursor: nil).contains("a"))
    }

    @Test func titlesAndNotificationsShowHiddenCharacters() {
        #expect(TerminalIntegration.title("a\u{202E}b\u{7}c") == "\u{1B}]2;a\u{FFFD}bc\u{1B}\\")
        #expect(TerminalIntegration.title(String(repeating: "👩‍💻", count: 100)).unicodeScalars.count <= 206)
        let kitty = TerminalIntegration.notification(title: "t\u{2066}", body: "b\u{200B}", appID: "a:p=x;\u{1B}\\b",
                                                     environment: ["TERM": "xterm-kitty"])
        #expect(kitty == "\u{1B}]99;i=apxb:d=0;t\u{FFFD}\u{1B}\\\u{1B}]99;i=apxb:d=1:p=body;b\u{FFFD}\u{1B}\\\u{07}")
    }
}

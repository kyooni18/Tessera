import TesseraTerminal
import Testing
@testable import Tessera

/// Text from a model, a file or a command can hold characters that reorder what a terminal shows or that show nothing.
/// They must be visible on screen, and copying must still give the text as it was.
@Suite struct HiddenTextTests {
    private func canvas(_ text: String, width: Int = 24) -> ScreenCanvas {
        var canvas = ScreenCanvas(width: width, height: 1)
        canvas.write(text, row: 0, column: 0)
        return canvas
    }

    private func shown(_ text: String) -> String {
        String(canvas(text).text(row: 0).reversed().drop { $0 == " " }.reversed())
    }

    private func bytes(_ canvas: ScreenCanvas) -> String {
        var renderer = TerminalRenderer(colorDepth: .none)
        return renderer.render(Theme.dark.frame(of: canvas), cursor: nil)
    }

    private func copied(_ canvas: ScreenCanvas) -> String {
        ScreenSelection(anchor: .init(row: 0, column: 0), head: .init(row: 0, column: canvas.width - 1)).text(in: canvas)
    }

    @Test(arguments: [
        ("rm \u{202E}fdp.x\u{202C} y", "rm \u{FFFD}fdp.x\u{FFFD} y"),
        ("a\u{2066}b\u{2069}c", "a\u{FFFD}b\u{FFFD}c"),
        ("pass\u{200B}word", "pass\u{FFFD}word"),
        ("a\u{2060}b\u{FEFF}c\u{AD}d\u{2028}e", "a\u{FFFD}b\u{FFFD}c\u{FFFD}d\u{FFFD}e"),
        ("a\u{200D}b\u{200C}c", "a\u{FFFD}b\u{FFFD}c"),
        // A message in tag characters, or in variation selectors, clings to the character before it.
        ("ok\u{E0072}\u{E006D}!", "ok\u{FFFD}!"),
        ("🏴\u{E0072}\u{E006D}\u{E007F}!", "🏴\u{FFFD}!"),
        ("❤\u{FE0F}\u{FE01}\u{E0100}!", "❤\u{FE0F}\u{FFFD}!"),
        ("\u{E0041}x", "\u{FFFD}x"),
        ("a\r\nb\u{1B}c", "a\u{FFFD}b\u{FFFD}c"),
    ]) func hiddenCharactersTakeAVisibleColumn(text: String, expected: String) {
        let canvas = canvas(text)
        #expect(shown(text) == expected)
        #expect(ScreenText.columns(of: text) == ScreenText.columns(of: expected))
        #expect(bytes(canvas).unicodeScalars.filter { TextSafety.isHidden($0) && $0 != "\u{FE0F}" }.isEmpty)
        #expect(Array(copied(canvas).unicodeScalars) == Array(text.unicodeScalars))
    }

    /// Joiners, selectors and marks that change how a character looks are text, not hidden.
    @Test(arguments: [
        ("👩‍💻", 2), ("❤️‍🔥", 2), ("👍🏽", 2), ("🇰🇷", 2), ("🏴\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}", 2),
        ("\u{1112}\u{1161}\u{11AB}", 2), ("e\u{301}\u{323}", 1), ("می\u{200C}خواهم", 7), ("क\u{94D}\u{200D}ष", 1), ("שלום", 4),
        ("葛\u{E0100}", 2), ("❤\u{FE0F}", 2), ("❤", 1), ("1\u{FE0F}\u{20E3}", 2), ("1\u{20E3}", 1), ("©\u{FE0F}", 2),
    ]) func visibleTextIsUnchanged(text: String, columns: Int) {
        #expect(ScreenText.columns(of: text) == columns)
        #expect(Array(shown(text).unicodeScalars) == Array(text.unicodeScalars))
        #expect(!bytes(canvas(text)).contains("\u{FFFD}"))
    }

    @Test func aMarkWithoutALetterIsShownOnACircle() {
        #expect(shown("\u{301}x") == "◌\u{301}x")
        #expect(ScreenText.columns(of: "\u{301}x") == 2)
        #expect(copied(canvas("\u{301}x")) == "\u{301}x")
    }

    @Test func aPileOfMarksIsCutAndCopiedWhole() {
        let pile = "a" + String(repeating: "\u{301}", count: 5000) + "b"
        #expect(shown(pile).unicodeScalars.count < 20)
        #expect(ScreenText.columns(of: pile) == 3)
        #expect(copied(canvas(pile)) == pile)
    }

    @Test func aTabTakesFourBlankColumns() {
        var canvas = canvas("a\tb")
        #expect(shown("a\tb") == "a    b")
        #expect(ScreenText.columns(of: "a\tb") == 6)
        #expect(copied(canvas) == "a\tb")
        // Writing over the start of a tab leaves ordinary blanks behind it.
        canvas.write("x", row: 0, column: 1)
        #expect(copied(canvas) == "ax   b")
    }

    /// Text typed one key at a time takes the columns it is drawn in.
    @Test func typedPiecesJoinTheCharacterBeforeThem() {
        for text in ["می\u{200C}خ", "e\u{301}x", "👩\u{200D}💻", "🇰🇷"] {
            var buffer = TextBuffer()
            for scalar in text.unicodeScalars { buffer.insert(Character(scalar)) }
            #expect(buffer == TextBuffer(text))
            #expect(buffer.caretPosition(in: buffer.visualLines(width: 20)).column == ScreenText.columns(of: text))
        }
        var buffer = TextBuffer("e-\u{200B}\u{301}")
        buffer.moveToStart(); buffer.moveRight()
        buffer.deleteForward(); buffer.deleteForward()
        #expect(buffer.count == 1 && buffer.cursor == 1)
    }
}

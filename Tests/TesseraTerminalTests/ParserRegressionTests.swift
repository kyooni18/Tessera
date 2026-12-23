import Testing
@testable import TesseraTerminal

/// Inputs the fuzzer found.
@Suite struct ParserRegressionTests {
    @Test func aCutOffCharacterDoesNotTakeTheNextSequence() {
        var parser = TerminalInputParser()
        #expect(parser.feed([0xE0] + Array("\u{1B}[A".utf8)) == [.key(KeyEvent(.up))])
        #expect(parser.feed(Array("\u{1B}O\u{1B}[A".utf8)) == [.key(KeyEvent(.char("O"), [.alt, .shift])), .key(KeyEvent(.up))])
    }

    @Test func aStallInsideThePasteEndMarkerKeepsThePasteWhole() {
        var parser = TerminalInputParser()
        #expect(parser.feed(Array("\u{1B}[200~hi\u{1B}[20".utf8)) == [])
        #expect(!parser.hasPending)
        #expect(parser.flush() == [])
        #expect(parser.feed(Array("1~".utf8)) == [.paste("hi")])
    }
}

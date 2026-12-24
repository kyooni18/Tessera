import Foundation
import Testing
@testable import Tessera

@Suite struct WideTextTests {
    /// What Apple Terminal 2.15 and Ghostty 1.4.0 both answered: docs/terminal-widths.md.
    @Test(arguments: [
        ("🖥", 1), ("🌶", 1), ("🕹", 1), ("㉈", 1), ("🖥\u{FE0F}", 2), ("🚀", 2), ("🥹", 2), ("한", 2), ("ㅎ", 2), ("〈", 2),
        ("☰", 2), ("䷀", 2), ("\u{A960}", 2), ("︐", 2), ("﹐", 2), ("\u{17000}", 2), ("\u{18D80}", 2), ("\u{1B001}", 2),
        ("\u{1B170}", 2), ("\u{1D300}", 2), ("🈁", 2), ("का", 2), ("क्ष", 2), ("नि", 2), ("தி", 2), ("กำ", 2), ("क", 1),
        ("ก\u{E34}", 1), ("·", 1), ("…", 1), ("①", 1), ("●", 1), ("─", 1), ("\u{FFFD}", 1), ("\u{1161}", 1),
    ]) func widthsAreWhatTerminalsUse(text: String, columns: Int) {
        #expect(ScreenText.columns(of: text) == columns)
    }

    /// Hangul takes two columns, so fitting and wrapping count columns and never split a syllable.
    @Test func wideCharactersCountTwoColumns() {
        #expect(ScreenText.fit("안녕하세요", 5) == "안녕…")
        #expect(ScreenText.fit("안녕하세요", 1) == "…")
        #expect(ScreenText.wrap("안녕 하세요", width: 4) == ["안녕", "하세", "요"])
    }

    @Test func emojiPresentationCountsTwoColumns() {
        #expect(ScreenText.columns(of: Character("🚀")) == 2)
        #expect(ScreenText.columns(of: Character("✅")) == 2)
        #expect(ScreenText.columns(of: Character("✓")) == 1)
        #expect(ScreenText.columns(of: Character("©")) == 1)
        #expect(ScreenText.fit("🚀xy", 3) == "🚀…")
    }

    @Test func wrappingWideCharactersPreservesOnlyExplicitBlankRows() {
        #expect(ScreenText.wrap("a🚀\n\n안\n", width: 1) == ["a", "🚀", "", "안", ""])
    }

    @Test func writingOverEitherHalfClearsTheOtherHalf() {
        var canvas = ScreenCanvas(width: 3, height: 1)
        canvas.write("안!", row: 0, column: 0, style: .init(on: .surface))
        let original = canvas

        canvas.write("x", row: 0, column: 0)
        let frame = Theme.dark.frame(of: canvas)
        #expect(frame[0, 0].text == "x")
        #expect(frame[0, 1].text == " ")
        #expect(canvas[0, 1].style.background == .surface)
        #expect(canvas.text(row: 0) == "x !")

        canvas = original
        canvas.write("x", row: 0, column: 1)
        #expect(canvas.text(row: 0) == " x!")
        #expect(canvas[0, 1].style.background == .surface)
    }

    @Test func fillingAcrossTwoWideCharactersClearsBothOutsideHalves() {
        var canvas = ScreenCanvas(width: 5, height: 1)
        canvas.write("안녕!", row: 0, column: 0, style: .init(on: .surface))
        canvas.fill(row: 0, column: 1, width: 2, style: .selected)

        #expect(canvas.text(row: 0) == "    !")
        #expect((0..<4).map { canvas[0, $0].style.background } == [.surface, .selected, .selected, .surface])
    }

    @Test func placingCopiesOnlyWholeCharactersAndClearsOverlappingHalves() {
        var source = ScreenCanvas(width: 5, height: 1)
        source.write("안x녕", row: 0, column: 0, style: .init(on: .raised))
        var canvas = ScreenCanvas(width: 4, height: 1)
        canvas.write("안녕", row: 0, column: 0)
        let original = canvas

        canvas.place(source, column: -1, lines: 0..<1, columns: 4)
        #expect(canvas.text(row: 0) == " x녕")
        #expect(canvas[0, 1].style.background == .raised)

        canvas = original
        canvas.place(source, column: 1, lines: 0..<1, columns: 5)
        #expect(canvas.text(row: 0) == " 안x")
        #expect(canvas[0, 2].text.isEmpty)

        canvas = original
        canvas.place(source, column: 3, lines: 0..<1, columns: 5)
        #expect(canvas == original)
    }
}

import Testing
@testable import Tessera

/// Layout takes short ways around work that Swift or Foundation would do for it. These check that the answers are the same.
@Suite struct ShortcutTests {
    @Test func characterShortcutsAgreeWithSwift() {
        var different: [String] = []
        for value in UInt32(0)...0x10FFFF {
            guard let scalar = Unicode.Scalar(value) else { continue }
            let character = Character(scalar)
            if character.isBlank != character.isWhitespace || character.isAlphabetic != character.isLetter
                || character.isNumeric != character.isNumber {
                different.append(String(value, radix: 16))
            }
        }
        #expect(different == [])
    }

    /// Swift calls a composed text and its decomposed form equal, but they are laid out from different scalars.
    @Test func layoutCacheTellsComposedTextFromDecomposed() {
        let composed = "cached caf\u{E9}", decomposed = "cached cafe\u{301}"
        for text in [composed, decomposed, composed] {
            let drawn = Markdown.sessionRows(text, width: 40).flatMap { $0 }.map(\.text).joined()
            #expect(Array(drawn.unicodeScalars) == Array(text.unicodeScalars))
        }
    }
}

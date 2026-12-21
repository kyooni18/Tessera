import Foundation
import Testing
@testable import Tessera

@Suite struct WideTextTests {
    /// Hangul takes two columns, so fitting and wrapping count columns and never split a syllable.
    @Test func wideCharactersCountTwoColumns() {
        #expect(ScreenText.fit("안녕하세요", 5) == "안녕…")
        #expect(ScreenText.fit("안녕하세요", 1) == "…")
        #expect(ScreenText.wrap("안녕 하세요", width: 4) == ["안녕", "하세", "요"])
    }
}

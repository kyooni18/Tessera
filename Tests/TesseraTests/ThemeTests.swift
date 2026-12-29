import Testing
import TesseraTerminal
@testable import Tessera

@Suite struct ThemeTests {
    @Test func customForegroundColourReplacesTheRole() {
        // A heat map with more steps than the roles: each cell asks for its own colour.
        var canvas = ScreenCanvas(width: 4, height: 1)
        let cold = RGB(1, 2, 3), hot = RGB(250, 251, 252)
        var coldStyle = ScreenLine.Style.plain
        coldStyle.customForeground = cold
        var hotStyle = ScreenLine.Style.plain
        hotStyle.customForeground = hot
        canvas.write("▁▁", row: 0, column: 0, style: coldStyle)
        canvas.write("▇▇", row: 0, column: 2, style: hotStyle)

        let frame = Theme.dark.frame(of: canvas)
        #expect(frame[0, 0].style.foreground == .rgb(cold))
        #expect(frame[0, 3].style.foreground == .rgb(hot))

        // Without a custom colour the role's colour is drawn as before.
        var plain = ScreenCanvas(width: 1, height: 1)
        plain.write("▁", row: 0, column: 0)
        #expect(Theme.dark.frame(of: plain)[0, 0].style.foreground == .rgb(Theme.dark.rgb(.text)))
    }
}

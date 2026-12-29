import Testing
@testable import Tessera

@Suite struct WidgetsTests {
    @Test func canvasFillClipsToTheRow() {
        var canvas = ScreenCanvas(width: 4, height: 1)
        canvas.write("abcd", row: 0, column: 0)

        canvas.fill(row: 0, column: -4, width: 2, style: .plain)
        canvas.fill(row: 0, column: 5, width: 2, style: .plain)
        canvas.fill(row: 0, column: 1, width: -1, style: .plain)
        #expect(canvas.text(row: 0) == "abcd")

        canvas.fill(row: 0, column: -1, width: 2, style: .plain)
        #expect(canvas.text(row: 0) == " bcd")
        canvas.fill(row: 0, column: 3, width: Int.max, style: .plain)
        #expect(canvas.text(row: 0) == " bc ")
    }

    @Test func readingOutsideTheCanvasGivesABlankCell() {
        let canvas = ScreenCanvas(width: 2, height: 1, background: .raised)
        for (row, column) in [(-1, 0), (1, 0), (0, -1), (0, 2)] {
            #expect(canvas[row, column].text == " ")
        }
    }

    @Test func barFillsInEighths() {
        var canvas = ScreenCanvas(width: 10, height: 1)
        canvas.drawBar(row: 0, column: 0, width: 4, fraction: 0.5, fill: .plain)
        #expect(canvas.text(row: 0).hasPrefix("██▁▁"))
        canvas.drawBar(row: 0, column: 0, width: 4, fraction: 0.375, fill: .plain)
        #expect(canvas.text(row: 0).hasPrefix("█▌▁▁"))
    }

    @Test func separateBarsLeaveNoTrackSoNeighboursStayApart() {
        var canvas = ScreenCanvas(width: 10, height: 1)
        // Without `separate`, the light track runs to the requested width and touches a neighbour.
        canvas.drawBar(row: 0, column: 0, width: 4, fraction: 0.5, fill: .plain)
        canvas.drawBar(row: 0, column: 4, width: 4, fraction: 1.0, fill: .plain)
        #expect(canvas.text(row: 0) == "██▁▁████  ")

        // With `separate`, the first bar draws only its own cells; the neighbour has a gap to sit against.
        var apart = ScreenCanvas(width: 10, height: 1)
        apart.drawBar(row: 0, column: 0, width: 4, fraction: 0.5, fill: .plain, separate: true)
        apart.drawBar(row: 0, column: 4, width: 4, fraction: 1.0, fill: .plain)
        #expect(apart.text(row: 0) == "██  ████  ")
    }

    @Test func boxCarriesItsTitle() {
        var canvas = ScreenCanvas(width: 20, height: 3)
        canvas.drawBox(Rect(width: 20, height: 3), title: "Hi")
        #expect(canvas.text(row: 0) == "╭─ Hi ─────────────╮")
        #expect(canvas.text(row: 2) == "╰──────────────────╯")
    }

    @Test func listKeepsSelectionInView() {
        var list = ListState()
        list.move(by: 7, count: 20, visible: 5)
        #expect(list.selection == 7 && list.offset == 3)
        list.move(by: -20, count: 20, visible: 5)
        #expect(list.selection == 0 && list.offset == 0)
    }

    @Test func scrollerFollowsTailUntilScrolled() {
        var scroller = Scroller()
        #expect(scroller.window(count: 100, visible: 10) == 90..<100)
        scroller.scroll(by: -5, count: 100, visible: 10)
        #expect(scroller.window(count: 100, visible: 10) == 85..<95)
        scroller.scroll(by: 500, count: 100, visible: 10)
        #expect(scroller.isFollowing)
    }
}

import Testing
@testable import Tessera

@Suite struct SelectionTests {
    @Test func dragSelectsBothCellsOfEachWideBoundaryCharacter() {
        var canvas = ScreenCanvas(width: 7, height: 1)
        canvas.write("a안x🚀z", row: 0, column: 0)
        let selection = ScreenSelection(anchor: .init(row: 0, column: 2), head: .init(row: 0, column: 4))

        #expect(selection.text(in: canvas) == "안x🚀")
        selection.highlight(&canvas)
        #expect((0..<7).map { canvas[0, $0].style.isHighlighted } == [false, true, true, true, true, true, false])
    }

    /// A selection outlives the frame it was made on, so the terminal may shrink until it lies partly or wholly outside.
    @Test(arguments: [0, 2]) func selectionBelowTheCanvasSelectsNothing(height: Int) {
        var canvas = ScreenCanvas(width: 4, height: height)
        let original = canvas
        let selection = ScreenSelection(anchor: .init(row: 5, column: 0), head: .init(row: 7, column: 2))

        #expect(selection.text(in: canvas) == "")
        selection.highlight(&canvas)
        #expect(canvas == original)
    }

    @Test func selectionReachingBelowTheCanvasStopsAtTheLastRow() {
        var canvas = ScreenCanvas(width: 4, height: 2)
        canvas.write("abcd", row: 0, column: 0)
        canvas.write("efgh", row: 1, column: 0)
        let selection = ScreenSelection(anchor: .init(row: 0, column: 2), head: .init(row: 5, column: 1))

        #expect(selection.text(in: canvas) == "cd\nefgh")
        selection.highlight(&canvas)
        #expect((0..<4).map { canvas[0, $0].style.isHighlighted } == [false, false, true, true])
        #expect((0..<4).allSatisfy { canvas[1, $0].style.isHighlighted })
    }
}

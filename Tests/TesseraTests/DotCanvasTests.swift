import Testing
import Tessera

@Suite struct DotCanvasTests {
    @Test func dotsShareACellAndTheHighestLayerStylesIt() {
        var dots = DotCanvas(columns: 2, rows: 1)
        dots.set(x: 0, y: 0, style: ScreenLine.Style(.error), layer: 1)
        dots.set(x: 1.9, y: 3.9, style: ScreenLine.Style(.muted))
        dots.set(x: -0.1, y: 0)
        dots.set(x: 4, y: 0)
        dots.set(x: .nan, y: 0)
        var canvas = ScreenCanvas(width: 4, height: 1)
        canvas.write("abcd", row: 0, column: 0)
        dots.draw(on: &canvas, row: 0, column: 1)
        #expect(canvas.text(row: 0) == "a⢁cd")
        #expect(canvas[0, 1].style.foreground == .error)
    }

    @Test func linesAreClippedAndDashed() {
        func row(_ change: (inout DotCanvas) -> Void) -> String {
            var dots = DotCanvas(columns: 4, rows: 1), canvas = ScreenCanvas(width: 4, height: 1)
            change(&dots)
            dots.draw(on: &canvas, row: 0, column: 0)
            return canvas.text(row: 0)
        }
        #expect(row { $0.line(from: (0, 0), to: (7, 0)) } == "⠉⠉⠉⠉")
        #expect(row { $0.line(from: (-1e12, 0), to: (1e12, 0)) } == "⠉⠉⠉⠉")
        #expect(row { $0.line(from: (0, 0), to: (3, 3)) } == "⠑⢄  ")
        #expect(row { $0.line(from: (0, 0), to: (7, 0), dash: (on: 1, off: 1)) } == "⠁⠁⠁⠁")
        #expect(row { $0.line(from: (0, 9), to: (7, 9)) } == "    ")
        #expect(row { $0.line(from: (0, 0), to: (.infinity, 0)) } == "    ")
    }

    @Test func aPatchHangingOverTheLeftEdgeLosesItsHiddenCells() {
        var dots = DotCanvas(columns: 2, rows: 1), canvas = ScreenCanvas(width: 2, height: 1)
        dots.set(x: 0, y: 0)
        dots.draw(on: &canvas, row: 0, column: -1)
        #expect(canvas.text(row: 0) == "  ")
    }
}

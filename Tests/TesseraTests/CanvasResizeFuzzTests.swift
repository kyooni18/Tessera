import FuzzSupport
import Testing
@testable import Tessera

@Suite struct CanvasResizeFuzzTests {
    private typealias Point = ScreenSelection.Point

    private enum Operation {
        case markdown
        case write(String, row: Int, column: Int)
        case fill(row: Int, column: Int, width: Int)
        case select(ScreenSelection)
        case resize(width: Int, height: Int)
    }

    private static func operations(_ random: inout Fuzz.Random) -> [Operation] {
        var width = 8
        var height = 4
        var operations: [Operation] = []
        for round in 0..<random.int(3...8) {
            if random.chance(4) { operations.append(.markdown) }
            for _ in 0..<random.int(1...3) {
                let row = random.int(-1...height)
                let column = random.int(-2...(width + 1))
                if random.chance(2) {
                    let text = random.pick(["한글", "🚀x", "a", "e\u{301}", "❤️", "x한🚀", "\u{301}", " "])
                    operations.append(.write(text, row: row, column: column))
                } else {
                    operations.append(.fill(row: row, column: column, width: random.int(1...(width + 4))))
                }
            }
            if width > 0, height > 0, round == 0 || random.chance(3) {
                let anchor = Point(row: random.int(0...(height - 1)),
                                   column: random.int(0...(width - 1)))
                let head = Point(row: random.int(0...(height - 1)), column: random.int(0...(width - 1)))
                operations.append(.select(ScreenSelection(anchor: anchor, head: head)))
            }
            width = random.chance(3) ? random.int(0...1) : random.int(2...12)
            height = random.chance(3) ? random.int(0...1) : random.int(2...6)
            operations.append(.resize(width: width, height: height))
        }
        return operations
    }

    @Test func contentAndSelectionSurviveResize() {
        let report = Fuzz.run("canvas resize", cases: 1800, generate: Self.operations) { operations, _ in
            var canvas = ScreenCanvas(width: 8, height: 4)
            var selection: ScreenSelection?
            let style = ScreenLine.Style(.accent, on: .code)
            for operation in operations {
                let before = canvas
                switch operation {
                case .markdown:
                    let rows = Markdown.sessionRows("**한글** and `🚀`", width: canvas.width)
                    for (row, spans) in rows.prefix(canvas.height).enumerated() {
                        var column = 0
                        for span in spans {
                            canvas.write(span.text, row: row, column: column, style: span.style)
                            column += ScreenText.columns(of: span.text)
                        }
                    }
                case let .write(text, row, column):
                    canvas.write(text, row: row, column: column, style: style)
                    if (row < 0 || row >= canvas.height || column >= canvas.width), canvas != before {
                        return "out-of-bounds write changed the canvas"
                    }
                case let .fill(row, column, width):
                    canvas.fill(row: row, column: column, width: width, style: style)
                    if (row < 0 || row >= canvas.height || column >= canvas.width || column + width <= 0),
                       canvas != before {
                        return "out-of-bounds fill changed the canvas"
                    }
                case let .select(drag):
                    selection = drag
                case let .resize(width, height):
                    // TerminalHost redraws into a fresh canvas; a caller can carry a painted region into it with place.
                    canvas = ScreenCanvas(width: width, height: height)
                    canvas.place(before, column: 0, lines: 0..<height, columns: width)
                    if let flaw = Self.checkCrop(canvas, from: before) { return flaw }
                }
                if let flaw = WideCellFuzzTests.flaw(in: canvas) { return flaw }
                if let selection, let flaw = Self.checkSelection(selection, in: canvas) { return flaw }
            }
            return nil
        }
        #expect(report == nil, "\(report ?? "")")
    }

    private static func checkCrop(_ canvas: ScreenCanvas, from old: ScreenCanvas) -> String? {
        let blank = ScreenCanvas(width: 1, height: 1)[0, 0]
        for row in 0..<canvas.height {
            for column in 0..<canvas.width {
                let inOld = row < old.height && column < old.width
                let cutsWide = column == canvas.width - 1 && old[row, column + 1].text.isEmpty
                let expected = inOld && !cutsWide ? old[row, column] : blank
                if canvas[row, column] != expected { return "resize copied the wrong cell at \(row),\(column)" }
            }
        }
        return nil
    }

    private static func checkSelection(_ selection: ScreenSelection, in canvas: ScreenCanvas) -> String? {
        let start = min(selection.anchor, selection.head)
        let end = max(selection.anchor, selection.head)
        var highlighted = canvas
        selection.highlight(&highlighted)
        var lines: [String] = []
        for row in 0..<canvas.height {
            var line = ""
            for column in 0..<canvas.width {
                let point = Point(row: row, column: column)
                let lead = canvas[row, column].text.isEmpty ? Point(row: row, column: column - 1) : point
                let tail = canvas[row, column + 1].text.isEmpty ? Point(row: row, column: column + 1) : point
                let selected = start != end && tail >= start && lead <= end
                var expected = canvas[row, column]
                if selected {
                    line += expected.source ?? expected.text
                    expected.style.background = .selected
                    expected.style.isHighlighted = true
                }
                if highlighted[row, column] != expected { return "wrong highlight at \(row),\(column)" }
            }
            if start != end, start.row <= row, row <= end.row, canvas.width > 0 {
                while line.unicodeScalars.last == " " || line.unicodeScalars.last == "\u{00A0}" {
                    line.unicodeScalars.removeLast()
                }
                lines.append(line)
            }
        }
        let expected = lines.joined(separator: "\n")
        let copied = selection.text(in: canvas)
        if copied != expected {
            return "copied \(String(reflecting: copied)); expected \(String(reflecting: expected))"
        }
        return nil
    }
}

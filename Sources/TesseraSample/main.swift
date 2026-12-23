import Foundation
import Tessera
import TesseraTerminal

// Draws one representative screen in the default dark and light themes: `swift run TesseraSample <directory>`.

let markdown = """
## Release notes
Wide text stays on the grid: **한글과 이모지** 🚀 take *exactly* two cells. See [the docs](https://example.com).

- [x] Boxes, bars and lists
- [ ] ~~Guess~~ look at `layouts`

```swift
// Paint with roles, not colours.
func greet(_ name: String) -> String {
    let count = 42
    return "안녕, \\(name)! ✅ \\(count)"
}
```

| Widget | 상태 | Cells |
|:--|:-:|--:|
| `drawBox` | ✅ 완료 | 1,240 |
| **Table** | 🚀 new | 96 |
| List | 진행 중 | 310 |
"""

func sampleScreen() -> ScreenCanvas {
    var canvas = ScreenCanvas(width: 92, height: 25)
    let (main, footer) = Rect(width: canvas.width, height: canvas.height).splitBottom(1)
    let (side, body) = main.splitLeft(30)
    let (top, bottom) = side.splitTop(12)

    canvas.drawBox(top, title: "Tasks")
    let tasks = [("✓", "Parse input"), ("✓", "Diff frames"), ("●", "한국어 줄바꿈 확인"), ("●", "Ship it 🚀"), ("○", "Read the logs"),
                 ("○", "Theme the editor"), ("○", "日本語テキスト"), ("○", "Write the README"), ("○", "Tag a release")]
    var list = ListState()
    let rows = top.inset(1)
    list.move(by: 2, count: tasks.count, visible: rows.height)
    for (index, task) in tasks.enumerated() {
        let row = rows.row + 1 + index
        if index == list.selection { canvas.fill(row: row, column: rows.column, width: rows.width, style: .selected) }
        let mark: ScreenLine.Style = task.0 == "✓" ? .init(.success) : task.0 == "●" ? .init(.warning) : .muted
        canvas.write(task.0, row: row, column: rows.column + 1, style: mark)
        canvas.write(task.1, row: row, column: rows.column + 3, style: index == list.selection ? .bold : .plain, maxWidth: rows.width - 4)
    }

    canvas.drawBox(bottom, title: "Usage")
    let usage: [(String, Double, ScreenLine.Style.Foreground)] = [("CPU", 0.37, .success), ("Memory", 0.68, .warning), ("Disk", 0.93, .error)]
    let gauges = bottom.inset(1)
    for (index, item) in usage.enumerated() {
        let row = gauges.row + index * 2
        canvas.write(item.0, row: row, column: gauges.column + 1, style: .muted)
        canvas.drawBar(row: row, column: gauges.column + 9, width: 13, fraction: item.1, fill: ScreenLine.Style(item.2))
        canvas.writeRight("\(Int((item.1 * 100).rounded()))%", row: row, in: Rect(row: row, column: gauges.column, width: gauges.width - 1, height: 1))
    }

    canvas.drawBox(body, title: "Notes")
    let page = body.inset(2)
    let lines = Markdown.lines(markdown, width: page.width).flatMap { Markdown.wrap($0, width: page.width) }
    for (index, line) in lines.prefix(page.height).enumerated() {
        var column = page.column
        for span in line {
            canvas.write(span.text, row: page.row + index, column: column, style: span.style, maxWidth: page.column + page.width - column)
            column += ScreenText.columns(of: span.text)
        }
    }

    canvas.fill(row: footer.row, column: 0, width: footer.width, style: ScreenLine.Style(on: .surface))
    canvas.write(" ❯ ", row: footer.row, column: 0, style: ScreenLine.Style(.accent, bold: true))
    canvas.write("다음 작업", row: footer.row, column: 3)
    canvas.writeRight("↑↓ move  ⏎ open  q quit ", row: footer.row, in: footer, style: .muted)
    return canvas
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: TesseraSample <output directory>\n".utf8))
    exit(2)
}
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let screen = sampleScreen()
let cursor = TerminalCursor(row: screen.height - 1, column: 12, shape: .bar)
for (name, theme) in [("dark", Theme.dark), ("light", Theme.light)] {
    let svg = SVGRenderer(theme: theme, title: "Tessera sample screen").render(theme.frame(of: screen), cursor: cursor)
    try Data(svg.utf8).write(to: directory.appendingPathComponent("sample-\(name).svg"))
}

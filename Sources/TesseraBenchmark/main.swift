import Foundation
import Tessera
import TesseraTerminal

// Measures what a frame costs, without a terminal: `swift run -c release TesseraBenchmark [filter]`.
//
// Each scenario draws frames the way a program does: lay text out, paint a canvas, turn it into a frame with a theme, and
// render the bytes. It uses only public API that Tessera has had from the start, so this file also builds in an old checkout.

struct Sample {
    var layout = 0.0, paint = 0.0, theme = 0.0, render = 0.0
    var bytes = 0
    var total: Double { layout + paint + theme + render }
}

/// The processor time `body` takes on this thread. Unlike time on the clock, it leaves out the time other programs take.
func milliseconds(_ body: () -> Void) -> Double {
    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    body()
    return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e6
}

func percentile(_ values: [Double], _ part: Double) -> Double {
    let sorted = values.sorted()
    return sorted[min(sorted.count - 1, Int(Double(sorted.count) * part))]
}

func pad(_ text: String, _ width: Int, left: Bool = false) -> String {
    let blank = String(repeating: " ", count: max(0, width - text.count))
    return left ? blank + text : text + blank
}

let filter = CommandLine.arguments.dropFirst().first

/// Prints the row of one scenario. `frame` draws frame number `index`; `warmUp` frames come first and are not counted.
func scenario(_ name: String, frames: Int, warmUp: Int = 5, _ frame: (Int) -> Sample) {
    if let filter, !name.localizedCaseInsensitiveContains(filter) { return }
    var samples: [Sample] = []
    for index in 0..<(warmUp + frames) {
        let sample = autoreleasepool { frame(index) }
        if index >= warmUp { samples.append(sample) }
    }
    func cell(_ value: Double) -> String { pad(String(format: "%.3f", value), 9, left: true) }
    let totals = samples.map(\.total)
    let stages: [KeyPath<Sample, Double>] = [\.layout, \.paint, \.theme, \.render]
    let row = [pad(name, 34), cell(percentile(totals, 0.5)), cell(percentile(totals, 0.95))]
        + stages.map { stage in cell(percentile(samples.map { $0[keyPath: stage] }, 0.5)) }
        + [pad("\(Int(percentile(samples.map { Double($0.bytes) }, 0.5)))", 8, left: true)]
    print("| " + row.joined(separator: " | ") + " |")
}

// MARK: Content

let answerPart = """
## Section NUMBER
The renderer keeps the frame it drew last and writes only the **cells that changed**, with as few cursor moves as it can. See
[the notes](https://example.com/notes) for *how* `TerminalRenderer` decides, and what it does NUMBER times.

- [x] Parse the input of part NUMBER
- [ ] Measure ~~by reading~~ by running `swift test`
1. 한국어 문장도 함께 흘러들어 옵니다 🚀 그리고 줄이 바뀝니다.

```swift
// Part NUMBER
func greet(_ name: String) -> String {
    let count = NUMBER
    return "안녕, \\(name)! \\(count)"
}
```

| Widget | 상태 | Cells |
|:--|:-:|--:|
| `drawBox` | ✅ 완료 | NUMBER |
| **Table** | 진행 중 | 96 |

> A quoted line, number NUMBER, that ends the section.


"""

func answer(bytes: Int) -> String {
    var text = ""
    var number = 1
    while text.utf8.count < bytes {
        text += answerPart.replacingOccurrences(of: "NUMBER", with: "\(number)")
        number += 1
    }
    return text
}

func table(rows: Int, tag: Int) -> String {
    "| File \(tag) | 설명 | Lines | State |\n|:--|:--|--:|:-:|\n" + (0..<rows).map {
        "| `Sources/File\($0).swift` | 파일 \($0)의 **짧은** 설명입니다 | \($0 * 37 % 900) | ✅ ok |\n"
    }.joined()
}

/// `text` cut into chunks of about `size` characters, as the prefixes a streamed reply grows through.
func prefixes(_ text: String, size: Int) -> [String] {
    var result: [String] = []
    var end = text.startIndex
    while let next = text.index(end, offsetBy: size, limitedBy: text.endIndex) {
        end = next
        result.append(String(text[..<end]))
    }
    return result
}

// MARK: Screens

typealias Rows = [[ScreenLine]]

/// A header, a page of rows beside an optional rail, and an input line.
func screen(_ width: Int, _ height: Int, rows: Rows, from top: Int, rail: Int = 0, input: String = "") -> ScreenCanvas {
    var canvas = ScreenCanvas(width: width, height: height)
    canvas.fill(row: 0, column: 0, width: width, style: ScreenLine.Style(on: .surface))
    canvas.write(" Tessera ", row: 0, column: 0, style: ScreenLine.Style(.accent, bold: true))
    for row in 1..<(height - 1) {
        if rail > 0 {
            canvas.write("\(row % 7 == 3 ? "●" : "○") Task \(row)", row: row, column: 1, style: .muted, maxWidth: rail - 2)
            canvas.write("│", row: row, column: rail - 1, style: ScreenLine.Style(.border))
        }
        let index = top + row - 1
        guard rows.indices.contains(index) else { continue }
        var column = rail
        for span in rows[index] {
            canvas.write(span.text, row: row, column: column, style: span.style)
            column += ScreenText.columns(of: span.text)
        }
    }
    canvas.write("❯ " + input, row: height - 1, column: 0)
    return canvas
}

/// The stages after layout.
func draw(_ renderer: inout TerminalRenderer, cursor: TerminalCursor? = nil, _ paint: () -> ScreenCanvas) -> Sample {
    var sample = Sample()
    var canvas = ScreenCanvas(width: 0, height: 0)
    var frame = TerminalFrame(columns: 0, rows: 0)
    var out = ""
    sample.paint = milliseconds { canvas = paint() }
    sample.theme = milliseconds { frame = Theme.dark.frame(of: canvas) }
    sample.render = milliseconds { out = renderer.render(frame, cursor: cursor) }
    sample.bytes = out.utf8.count
    return sample
}

// MARK: Scenarios

print("Milliseconds of processor time for each frame. The stages are medians; bytes are the median of what goes to the terminal.\n")
print("| " + [pad("scenario", 34)].joined() + " | " + ["median", "p95", "layout", "paint", "theme", "render"].map { pad($0, 9, left: true) }
    .joined(separator: " | ") + " | " + pad("bytes", 8, left: true) + " |")
print("|" + String(repeating: "-", count: 36) + String(repeating: "|----------:", count: 6) + "|---------:|")

for (width, height) in [(80, 24), (200, 60), (400, 120)] {
    let size = "\(width)x\(height)"
    let rows = Markdown.sessionRows(answer(bytes: 30_000), width: width)
    var renderer = TerminalRenderer(colorDepth: .trueColor)
    scenario("first frame \(size)", frames: 100) { _ in
        renderer.invalidate()
        return draw(&renderer) { screen(width, height, rows: rows, from: 0) }
    }
    scenario("same frame again \(size)", frames: 100) { _ in
        draw(&renderer) { screen(width, height, rows: rows, from: 0) }
    }
    scenario("one typed character \(size)", frames: 100) { index in
        let input = String(repeating: "x", count: index % 60)
        return draw(&renderer, cursor: TerminalCursor(row: height - 1, column: 2 + input.count)) {
            screen(width, height, rows: rows, from: 0, input: input)
        }
    }
    scenario("scroll one row \(size)", frames: 200) { index in
        draw(&renderer) { screen(width, height, rows: rows, from: index) }
    }
    scenario("scroll beside a rail \(size)", frames: 200) { index in
        draw(&renderer) { screen(width, height, rows: rows, from: index, rail: 28) }
    }
}

do {
    let line = "한글과 이모지가 섞인 긴 줄입니다 🚀 가족 👨‍👩‍👧 하트 ❤️ 깃발 🇰🇷 그리고 漢字와 かな 텍스트 ✅ "
    let rows: Rows = (0..<300).map { index in
        [ScreenLine("\(index) " + String(repeating: line, count: 3), ScreenLine.Style(index % 2 == 0 ? .text : .accent))]
    }
    var renderer = TerminalRenderer(colorDepth: .trueColor)
    scenario("Hangul and emoji, first 200x60", frames: 100) { _ in
        renderer.invalidate()
        return draw(&renderer) { screen(200, 60, rows: rows, from: 0) }
    }
    scenario("Hangul and emoji, scroll 200x60", frames: 200) { index in
        draw(&renderer) { screen(200, 60, rows: rows, from: index) }
    }
}

/// Lays each text out at 120 columns and draws its last page.
func stream(_ name: String, _ texts: @autoclosure () -> [String], warmUp: Int = 0) {
    if let filter, !name.localizedCaseInsensitiveContains(filter) { return }
    let texts = texts()
    var renderer = TerminalRenderer(colorDepth: .trueColor)
    scenario(name, frames: texts.count - warmUp, warmUp: warmUp) { index in
        var rows: Rows = []
        let layout = milliseconds { rows = Markdown.sessionRows(texts[index], width: 120) }
        var sample = draw(&renderer) { screen(120, 40, rows: rows, from: max(0, rows.count - 38)) }
        sample.layout = layout
        return sample
    }
}

let long = answer(bytes: 100_000)
stream("answer streamed to 100 KB", prefixes(long, size: 500))
stream("table streamed to 300 rows", prefixes(table(rows: 300, tag: 0), size: 200))
stream("code streamed to 1000 lines", prefixes("```swift\n" + String(repeating: "    let value = compute(\"text\", 42) // 한글 note\n", count: 1000), size: 500))
stream("whole 100 KB answer, not seen", (0..<23).map { "Answer \($0)\n\n" + long }, warmUp: 3)
stream("table of 500 rows, not seen", (0..<23).map { table(rows: 500, tag: $0) }, warmUp: 3)

do {
    var renderer = TerminalRenderer(colorDepth: .trueColor)
    scenario("one typed character, 100 KB above", frames: 60) { index in
        var rows: Rows = []
        let layout = milliseconds { rows = Markdown.sessionRows(long, width: 120) }
        var sample = draw(&renderer) { screen(120, 40, rows: rows, from: rows.count - 38, input: String(repeating: "x", count: index % 60)) }
        sample.layout = layout
        return sample
    }
}

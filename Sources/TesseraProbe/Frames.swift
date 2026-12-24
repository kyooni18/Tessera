import Foundation
import Tessera
import TesseraTerminal

private let page = """
## 한국어 문서 with English
터미널은 글자마다 **차지하는 칸**이 다르다. A line that mixes 한글, 漢字 and ascii.

| 항목 | 상태 | Cells |
|:--|:-:|--:|
| `drawBox` | ✅ 완료 | 1,240 |
| **Table** | 🚀 new | 96 |
| ❤️ heart | 1️⃣ key | 310 |
| 👨‍👩‍👧 family | 🇰🇷 flag | 7 |

- 첫 번째 항목
- decomposed \u{1112}\u{1161}\u{11AB}\u{1100}\u{1173}\u{11AF} and e\u{301}
- hidden \u{202E}abc\u{202C} and\u{200B}zero
- ☝🏽 ⚠️ ✈️ symbols, ❤ ⚠ ✈ text
- Hindi का क्ष नि, Thai กำ, سلام
"""

/// Each scenario is the list of frames that lead to its last one. A rule stands at the right edge, so a shifted row is seen.
private func scenarios(width: Int, height: Int) -> [(String, [ScreenCanvas])] {
    let lines = (0..<4).flatMap { _ in Markdown.lines(page, width: width - 8).flatMap { Markdown.wrap($0, width: width - 8) } }
    func canvas(_ draw: (inout ScreenCanvas) -> Void) -> ScreenCanvas {
        var canvas = ScreenCanvas(width: width, height: height)
        draw(&canvas)
        for row in 0..<height { canvas.write("│", row: row, column: width - 1, style: .muted) }
        return canvas
    }
    func put(_ line: [ScreenLine], _ row: Int, _ canvas: inout ScreenCanvas) {
        var column = 2
        for span in line {
            canvas.write(span.text, row: row, column: column, style: span.style, maxWidth: width - 2 - column)
            column += ScreenText.columns(of: span.text)
        }
    }
    func scrolled(_ top: Int) -> ScreenCanvas {
        canvas { canvas in for row in 0..<height where top + row < lines.count { put(lines[top + row], row, &canvas) } }
    }
    let emoji = ["❤️", "1️⃣", "👨‍👩‍👧", "🇰🇷", "☝🏽", "⚠️", "🚀", "한", "\u{1112}\u{1161}\u{11AB}", "का", "e\u{301}", "🏴󠁧󠁢󠁳󠁣󠁴󠁿", "✈️", "🖥️", "กำ", "🥹"]
    func cells(_ text: (Int, Int) -> String) -> ScreenCanvas {
        canvas { canvas in
            for row in 0..<height { for column in 0..<(width / 3 - 1) { canvas.write(text(row, column), row: row, column: column * 3) } }
        }
    }
    let full = cells { emoji[($0 + $1) % emoji.count] }
    var random = SystemRandomNumberGenerator.Seeded(state: 20261224)
    var words = (0..<height).map { _ in "" }
    let mixed = (0..<60).map { step in
        if step % 3 == 0 { words.removeFirst(); words.append("") }
        for _ in 0..<4 {
            let row = Int(random.next() % UInt64(height))
            words[row] = (0..<(random.next() % 14)).map { _ in (emoji + ["ab", " ", "x", "漢字", "…", "─"])[Int(random.next() % 22)] }.joined()
        }
        return canvas { canvas in for row in 0..<height { canvas.write(words[row], row: row, column: 1, maxWidth: width - 3) } }
    }
    // Wide characters in the last columns, where a terminal that draws more has no room. No rule stands here.
    func edge(_ shift: Int) -> ScreenCanvas {
        var canvas = ScreenCanvas(width: width, height: height)
        for row in 0..<height {
            let text = emoji[(row + shift) % emoji.count]
            canvas.write("ab" + text, row: row, column: width - 2 - ScreenText.columns(of: text))
        }
        return canvas
    }
    // Only the emoji changes, and the text after it must survive.
    func neighbours(_ shift: Int) -> ScreenCanvas {
        canvas { canvas in
            for row in 0..<height {
                canvas.write(emoji[(row + shift) % emoji.count], row: row, column: 3)
                canvas.write("|text after 한글 it", row: row, column: 5)
            }
        }
    }
    return [
        ("neighbours", [1, 2, 0].map(neighbours)),
        ("edge", [1, 0].map(edge)),
        ("scroll", [0, 3, 4, 9, 7, 2, 5].map(scrolled)),
        ("paint-over", [full, cells { $1 % 2 == 0 ? emoji[($0 + $1) % emoji.count] : "ab" }, cells { $1 % 4 == 0 ? "x" : $1 % 2 == 0 ? emoji[($0 + $1) % emoji.count] : "ab" }]),
        ("shrink", [full, canvas { $0.write("only this", row: 1, column: 1) }]),
        ("mixed", mixed),
    ]
}

extension SystemRandomNumberGenerator {
    /// The same frames in every run.
    struct Seeded {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state >> 33
        }
    }
}

/// Draws each scenario twice, first change by change and then whole, and waits after each picture. `directory` gets a file
/// `ready` with the name of the picture; whoever takes it deletes the file, and the next one is drawn.
func drawFrames(in directory: String) throws {
    let session = try TerminalSession.start { _ in }
    defer { session.stop() }
    let ready = directory + "/ready"
    func wait(_ name: String) throws {
        try Data(name.utf8).write(to: URL(fileURLWithPath: ready), options: .atomic)
        for _ in 0..<1200 where FileManager.default.fileExists(atPath: ready) { usleep(50_000) }
    }
    // A new window may still be on its way to its size.
    usleep(700_000)
    let size = session.size
    for (name, canvases) in scenarios(width: size.columns, height: size.rows) {
        var renderer = TerminalRenderer(colorDepth: .detect(environment: ProcessInfo.processInfo.environment))
        for canvas in canvases {
            session.write(renderer.render(Theme.dark.frame(of: canvas), cursor: nil))
            usleep(20_000)
        }
        try wait(name + "-changes")
        renderer.invalidate()
        if let last = canvases.last { session.write(renderer.render(Theme.dark.frame(of: last), cursor: nil)) }
        try wait(name + "-whole")
    }
}

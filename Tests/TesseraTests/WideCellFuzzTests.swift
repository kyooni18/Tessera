import FuzzSupport
import Testing
@testable import Tessera

/// Wide and narrow characters written over each other, fills clipped to the canvas, and the cell invariants that two bugs
/// broke: a reversed fill range trapped, and overwriting one half of a wide character left the other half behind. Every
/// case checks that a wide cell keeps exactly one continuation, that no continuation starts a pair, and that a row's
/// cells add up to its width. Rows and columns are drawn against the canvas being painted, so writes land on the cells
/// that matter most of the time. See `Fuzz` for how to run it longer.
@Suite struct WideCellFuzzTests {
    private static let glyphs = [
        "a", "b", " ", " ", "안", "녕", "漢", "ａ", "🚀", "❤", "1", "\u{1100}", "\u{1161}", "\u{115F}",
        "\u{11A8}", "\u{301}", "\u{300}\u{300}", "\u{200D}", "\u{FE0F}", "🏽", "\u{20E3}", "\u{202E}",
        "\u{2066}", "\u{200B}", "\u{FEFF}", "\u{FFFD}", "\t", "\u{E007F}", "🇰", "🏴", "\u{E0067}",
    ]

    private enum Op: CustomStringConvertible {
        case write(text: String, maxWidth: Int?)
        case fill(width: Int)
        case place(columns: Int)
        case restyle

        var description: String {
            switch self {
            case let .write(text, maxWidth):
                "write(text: \(String(reflecting: text)), maxWidth: \(maxWidth.map { String($0) } ?? "nil"))"
            case let .fill(width):
                "fill(width: \(width))"
            case let .place(columns):
                "place(columns: \(columns))"
            case .restyle:
                "restyle"
            }
        }
    }

    private static func operations(_ random: inout Fuzz.Random) -> [Op] {
        var ops: [Op] = []
        for _ in 0..<random.int(1...10) {
            switch random.int(0...3) {
            case 0:
                var text = ""
                for _ in 0..<random.int(1...4) { text += random.pick(glyphs) }
                let maxWidth = random.chance(3) ? random.pick([Int.min, Int.max, -1, 0, 1]) : random.int(0...20)
                ops.append(.write(text: text, maxWidth: maxWidth))
            case 1:
                let width = random.chance(4) ? random.pick([Int.min, Int.max, -1, 0]) : random.int(0...20)
                ops.append(.fill(width: width))
            case 2:
                let columns = random.chance(4) ? random.pick([Int.min, Int.max, -1, 0]) : random.int(0...20)
                ops.append(.place(columns: columns))
            default:
                ops.append(.restyle)
            }
        }
        return ops
    }

    /// Two thirds of the time inside the canvas, otherwise just past an edge or at an extreme.
    private static func inside(_ random: inout Fuzz.Random, _ limit: Int) -> Int {
        if limit > 0, !random.chance(3) { return random.int(0...(limit - 1)) }
        return random.chance(10) ? random.pick([Int.min, Int.max, -1, limit]) : random.int(-1...(limit + 1))
    }

    /// Every wide cell keeps exactly one continuation, no continuation has no lead, and a row's cells add to its width.
    private static func flaw(in canvas: ScreenCanvas) -> String? {
        for row in 0..<canvas.height {
            var sum = 0
            var column = 0
            while column < canvas.width {
                let text = canvas[row, column].text
                if text.isEmpty { return "continuation without its lead at \(row),\(column)" }
                let wide = column + 1 < canvas.width && canvas[row, column + 1].text.isEmpty
                // A lone vowel or final consonant sits on a circle, which Swift does not count as one character.
                let columns = ScreenText.columns(of: text.first == "◌" && text.count > 1 ? String(text.dropFirst()) : text)
                if columns != (wide ? 2 : 1) {
                    return "\(String(reflecting: text)) takes \(columns) columns in \(wide ? 2 : 1) cells at \(row),\(column)"
                }
                sum += columns
                column += wide ? 2 : 1
            }
            if sum != canvas.width { return "row \(row) adds up to \(sum), not \(canvas.width)" }
        }
        return nil
    }

    @Test func wideCellsStayPairedUnderRandomPaint() {
        let report = Fuzz.run("wide cells", cases: 3000, generate: Self.operations) { ops, random in
            var canvas = ScreenCanvas(width: random.int(0...16), height: random.int(0...4))
            var other = ScreenCanvas(width: random.int(0...16), height: random.int(0...4))
            for _ in 0..<random.int(0...6) {
                other.write(random.pick(Self.glyphs), row: Self.inside(&random, other.height),
                            column: Self.inside(&random, other.width))
            }
            if let flaw = Self.flaw(in: other) { return "seeded source: \(flaw)" }
            let style = ScreenLine.Style(.accent, on: .code, underline: true, link: "http://a/")
            for op in ops {
                switch op {
                case let .write(text, maxWidth):
                    canvas.write(text, row: Self.inside(&random, canvas.height), column: Self.inside(&random, canvas.width),
                                 style: style, maxWidth: maxWidth)
                case let .fill(width):
                    canvas.fill(row: Self.inside(&random, canvas.height), column: Self.inside(&random, canvas.width),
                                width: width, style: style)
                case let .place(columns):
                    let top = Self.inside(&random, canvas.height), bottom = Self.inside(&random, canvas.height)
                    canvas.place(other, column: Self.inside(&random, canvas.width), lines: min(top, bottom)..<max(top, bottom),
                                 columns: columns)
                case .restyle:
                    let from = Self.inside(&random, canvas.width), to = Self.inside(&random, canvas.width)
                    canvas.restyle(row: Self.inside(&random, canvas.height), columns: min(from, to)..<max(from, to)) {
                        $0.isBold = true
                    }
                }
                if let flaw = Self.flaw(in: canvas) { return "\(op): \(flaw)" }
            }
            for row in 0..<canvas.height {
                _ = canvas.spans(row: row)
                _ = canvas.text(row: row)
            }
            _ = Theme.dark.frame(of: canvas)
            return nil
        }
        #expect(report == nil, "\(report ?? "")")
    }
}

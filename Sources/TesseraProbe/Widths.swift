import Foundation
import Tessera
import TesseraTerminal

/// One text with the columns Tessera gives it, and what a terminal says.
struct Measurement {
    var group: String
    /// What Tessera sends for the text: hidden characters are already replaced.
    var drawn: String
    var original: String
    var tessera: Int
    var terminal: Int?
    /// Whether the renderer places the cell after this character itself.
    var isPlaced: Bool

    init(_ group: String, _ text: String) {
        (self.group, original) = (group, text)
        tessera = ScreenText.columns(of: text)
        var canvas = ScreenCanvas(width: tessera, height: 1)
        canvas.write(text, row: 0, column: 0)
        drawn = canvas.text(row: 0)
        isPlaced = (0..<tessera).contains { TerminalRenderer.hasDisputedWidth(canvas[0, $0].text) }
    }
}

let chosen: [(String, [String])] = [
    ("ASCII", ["a", "~", "Hello"]),
    ("Korean", ["한", "한글", "\u{1112}\u{1161}\u{11AB}", "\u{1100}\u{1161}", "ㅎ", "\u{1112}", "\u{1161}", "\u{A960}\u{1161}"]),
    ("CJK", ["漢", "あ", "ア", "ｱ", "Ａ", "「", "が", "か\u{3099}", "ｶﾞ", "𠮷", "㋿"]),
    ("Ambiguous width", ["·", "…", "—", "“", "①", "→", "×", "±", "°", "§", "α", "Я", "■", "●", "★", "☆", "♥", "※", "\u{FFFD}", "❯", "✓", "⏎"]),
    ("Emoji", ["🚀", "✅", "⌚", "🫠", "🟢", "🥹", "🛜", "🫩"]),
    ("Text symbols", ["❤", "☀", "✈", "⚠", "ℹ", "▶", "©", "🖥", "🌶", "🏷", "🅰", "🕹"]),
    ("Selector 16", ["❤️", "☀️", "✈️", "⚠️", "ℹ️", "▶️", "©️", "🖥️", "🌶️", "🕹️", "🚀\u{FE0F}"]),
    ("Selector 15", ["❤\u{FE0E}", "⌚\u{FE0E}", "🚀\u{FE0E}"]),
    ("Keycaps", ["1️⃣", "#️⃣", "1\u{20E3}"]),
    ("Flags", ["🇰🇷", "🇺🇸", "🇰", "🏴󠁧󠁢󠁳󠁣󠁴󠁿", "🏳️‍🌈"]),
    ("Skin tones", ["👍🏽", "☝🏽", "🏽", "🤝🏿"]),
    ("Joined emoji", ["👨‍👩‍👧", "👩‍💻", "❤️‍🔥", "🐻‍❄️", "🧑🏽‍🚀"]),
    ("Combining marks", ["e\u{301}", "a\u{300}\u{301}\u{302}", "ก\u{E34}", "ש\u{5B8}", "\u{301}", "ẹ\u{308}"]),
    ("Joining scripts", ["क", "का", "क्ष", "नि", "தி", "กำ", "س", "سلام", "می\u{200C}خواهم", "ක\u{DCA}\u{200D}ය"]),
    ("Box drawing", ["─", "│", "┌", "╭", "█", "░", "▏", "⠿", "\u{E0B0}", "🭰"]),
    ("Hidden, as drawn", ["\u{202E}", "\u{2066}", "\u{200B}", "\u{FEFF}", "\u{2060}", "\u{E0041}", "a\u{200D}", "\u{AD}", "\u{3164}", "\t"]),
]

/// Every assigned character that Tessera draws alone, and every combining mark on a letter. The big blocks of ideographs and
/// syllables are sampled.
func sweep() -> [Measurement] {
    var out: [Measurement] = []
    for value in UInt32(0xA0)...0x323AF {
        guard let scalar = Unicode.Scalar(value) else { continue }
        switch value {
        case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7A3, 0x17000...0x18CFF, 0x20000...0x323AF: if value % 97 != 0 { continue }
        default: break
        }
        switch scalar.properties.generalCategory {
        case .unassigned, .privateUse, .control, .surrogate, .lineSeparator, .paragraphSeparator: continue
        case .nonspacingMark, .enclosingMark: out.append(Measurement("mark", "a" + String(scalar)))
        default: out.append(Measurement("single", String(scalar)))
        }
    }
    return out
}

/// Asks the terminal, and writes one line for each text: group, code points, Tessera's columns, the terminal's, placed or not.
func measureWidths(to path: String) throws {
    guard let terminal = RawTerminal() else { fail("widths needs a terminal") }
    guard terminal.widths(of: ["a"]) == [1] else { fail("this terminal does not answer CSI 6 n") }
    var all = chosen.flatMap { group in group.1.map { Measurement(group.0, $0) } } + sweep()
    var unanswered = 0
    for start in stride(from: 0, to: all.count, by: 64) {
        let range = start..<min(start + 64, all.count)
        for (index, width) in zip(range, terminal.widths(of: all[range].map(\.drawn))) {
            all[index].terminal = width
            if width == nil { unanswered += 1 }
        }
        if unanswered > 20 { fail("this terminal stopped answering") }
    }
    let environment = ProcessInfo.processInfo.environment
    let name = [environment["TERM_PROGRAM"], environment["TERM_PROGRAM_VERSION"]].compactMap { $0 }.joined(separator: " ")
    var text = "# \(name)\n"
    for item in all {
        let points = item.original.unicodeScalars.map { String($0.value, radix: 16, uppercase: true) }.joined(separator: " ")
        text += [item.group, points, "\(item.tessera)", item.terminal.map(String.init) ?? "-", item.isPlaced ? "placed" : ""]
            .joined(separator: "\t") + "\n"
    }
    try Data(text.utf8).write(to: URL(fileURLWithPath: path), options: .atomic)
}

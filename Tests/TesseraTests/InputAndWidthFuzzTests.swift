import FuzzSupport
import Testing
@testable import Tessera
@testable import TesseraTerminal

/// Escape sequences with huge, empty or endless numbers and hex channels fed into the input parser, and random code points
/// fed into width, fit and wrap. The traps so far came from numbers and code points nobody wrote by hand, so this mixes
/// those in. Every case only asserts that nothing traps, that the parser settles after a flush, and that wrapping returns a
/// bounded number of rows. See `Fuzz` for how to run it longer.
@Suite struct InputAndWidthFuzzTests {
    private static let finals = ["u", "~", "A", "M", "m", "R", "t", "I", "O", "$", "@", "\u{7F}", "\u{0}"]
    private static let numbers = [
        "0", "1", "27", "65535", "4294967296", "9223372036854775807", "9223372036854775808", "18446744073709551616",
        "99999999999999999999999999999", "-1", "-9223372036854775808", "00000000000000000000000000000000001",
    ]

    /// A number that is either a known edge value, or a run of random digits of any length.
    private static func number(_ random: inout Fuzz.Random) -> String {
        if random.chance(2) { return random.pick(numbers) }
        return String((0..<random.int(1...25)).map { _ in Character(String(random.int(0...9))) })
    }

    /// Random scalars across the whole range, with joiners, modifiers and tags that change widths.
    private static func scalar(_ random: inout Fuzz.Random) -> Character? {
        if random.chance(3) {
            return Character(random.pick(["\u{200D}", "\u{FE0F}", "\u{1F3FD}", "\u{301}", "\u{E007F}", "\u{2066}", "\u{202E}", "🇰"]))
        }
        return Unicode.Scalar(UInt32(random.int(0...0x10FFFF))).map { Character($0) }
    }

    private static func sequence(_ random: inout Fuzz.Random) -> [UInt8] {
        var text = ""
        for _ in 0..<random.int(0...6) {
            switch random.int(0...4) {
            case 0:
                // CSI with a parameter list of huge numbers, then a final byte.
                text += "\u{1B}["
                text += (0..<random.int(0...4)).map { _ in number(&random) }.joined(separator: random.pick([";", ":", "::"]))
                text += random.pick(finals)
            case 1:
                // OSC colour reply with a hex channel of any length, ended by BEL or ST.
                let hex = String((0..<random.int(0...20)).map { _ in Character(String(random.pick(Array("0123456789abcdefABCDEF/")))) })
                text += "\u{1B}]11;rgb:" + hex + random.pick(["\u{7}", "\u{1B}\\", ""])
            case 2:
                text += "\u{1B}[<" + number(&random) + ";" + number(&random) + ";" + number(&random) + random.pick(["M", "m"])
            case 3:
                if let character = scalar(&random) { text.append(character) }
            default:
                text += random.pick(["\u{1B}", "\u{1B}[", "\u{1B}O", "\u{7}", "\r", "\n", "\u{1B}[200~", "\u{1B}[201~"])
            }
        }
        var bytes = Array(text.utf8)
        // Some raw bytes, which may break UTF-8 anywhere.
        for _ in 0..<random.int(0...3) where random.chance(4) {
            bytes.insert(UInt8(random.int(0...255)), at: random.int(0...bytes.count))
        }
        return bytes
    }

    private static func scalarText(_ random: inout Fuzz.Random) -> String {
        var text = ""
        for _ in 0..<random.int(0...30) {
            if let character = scalar(&random) { text.append(character) }
        }
        return text
    }

    @Test func parserSurvivesHugeNumbersAndSplitsCleanly() {
        let report = Fuzz.run("input numbers", cases: 2000, generate: { random in
            (0..<random.int(1...4)).flatMap { _ in Self.sequence(&random) }
        }) { bytes, random in
            var parser = TerminalInputParser()
            var cut = 0
            while cut < bytes.count {
                let next = min(bytes.count, cut + random.int(1...7))
                _ = parser.feed(bytes[cut..<next])
                cut = next
            }
            _ = parser.flush()
            if parser.hasPending { return "still pending after flush: \(bytes)" }
            return nil
        }
        #expect(report == nil, "\(report ?? "")")
    }

    @Test func widthFitAndWrapSurviveRandomScalars() {
        let report = Fuzz.run("width", cases: 2000, generate: { random in
            (0..<random.int(1...2)).map { _ in Self.scalarText(&random) }
        }) { parts, random in
            let text = parts.joined()
            let width = random.chance(3) ? random.int(-2...2) : random.int(3...80)
            _ = ScreenText.columns(of: text)
            if ScreenText.columns(of: ScreenText.fit(text, width)) > max(0, width) {
                return "fit \(width) is wider than the width: \(String(reflecting: text))"
            }
            let rows = ScreenText.wrap(text, width: width)
            if width <= 0, !rows.isEmpty { return "rows at width \(width): \(rows.count)" }
            // Every row takes at least one scalar, except a blank row for an empty paragraph, so the count is bounded by the
            // scalars and the lines. A row count beyond that means the wrap made rows out of nothing.
            let scalars = text.unicodeScalars.count
            if rows.count > 2 * scalars + 1 {
                return "wrap made \(rows.count) rows from \(scalars) scalars at width \(width)"
            }
            return nil
        }
        #expect(report == nil, "\(report ?? "")")
    }
}

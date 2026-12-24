import FuzzSupport
import Testing
@testable import TesseraTerminal

/// Random and structured byte streams into the input parser. See `Fuzz` for how to run it longer.
@Suite struct ParserFuzzTests {
    private static let fragments: [[UInt8]] = [
        "\u{1B}", "\u{1B}", "\u{1B}[", "\u{1B}[<", "\u{1B}[?", "\u{1B}O", "\u{1B}]", "[", "O", "]", ";", ":", "<", "?", "0", "1",
        "5", "27", "200", "201", "9223372036854775807", "-", "~", "u", "M", "m", "A", "Z", "I", "11;rgb:", "ffff/0/80", "/",
        "\u{7}", "\\", "\u{1B}\\", "\u{1B}[200~", "\u{1B}[201~", "\r", "\n", "\t", "a", " ", "é", "안", "👨‍👩‍👧", "\u{FFFD}",
    ].map { Array($0.utf8) } + [[0xC3], [0xE0], [0xED, 0xA0], [0xEF, 0xBF], [0xF0, 0x9F], [0x80], [0xBF], [0xFF], [0x7F], [0]]

    private static func stream(_ random: inout Fuzz.Random) -> [UInt8] {
        var bytes: [UInt8] = []
        for _ in 0..<random.int(0...24) {
            if random.chance(8) {
                bytes.append(UInt8(random.int(0...255)))
            } else {
                bytes += random.pick(fragments)
            }
        }
        return bytes
    }

    private static func events(_ chunks: [ArraySlice<UInt8>]) -> (events: [TerminalEvent], pending: Bool) {
        var parser = TerminalInputParser()
        var events: [TerminalEvent] = []
        for chunk in chunks { events += parser.feed(chunk) }
        events += parser.flush()
        return (events, parser.hasPending)
    }

    @Test func splittingAStreamDoesNotChangeItsEvents() {
        let report = Fuzz.run("parser", cases: 1500, generate: Self.stream) { bytes, random in
            let whole = Self.events([bytes[...]])
            if whole.pending { return "bytes are still pending after flush" }
            var splits: [[ArraySlice<UInt8>]] = [bytes.indices.map { bytes[$0...$0] }]
            // Every single cut, then some random ways into several pieces.
            splits += bytes.indices.map { [bytes[..<$0], bytes[$0...]] }
            for _ in 0..<4 {
                var chunks: [ArraySlice<UInt8>] = []
                var start = 0
                while start < bytes.count {
                    let end = min(bytes.count, start + random.int(1...9))
                    chunks.append(bytes[start..<end])
                    start = end
                }
                splits.append(chunks)
            }
            for chunks in splits {
                let split = Self.events(chunks)
                if split.events != whole.events || split.pending {
                    return "chunks \(chunks.map { Array($0) }) gave \(split.events), one read gave \(whole.events)"
                }
            }
            return nil
        }
        #expect(report == nil, "\(report ?? "")")
    }

    /// Broken UTF-8 and cut-off sequences end where the next sequence starts, and do not take it with them.
    @Test func garbageDoesNotSwallowTheNextSequence() {
        let report = Fuzz.run("parser resync", cases: 3000, generate: Self.stream) { bytes, _ in
            // The BEL ends an open OSC reply, and the marker an open paste.
            let events = Self.events([(bytes + Array("\u{7}\u{1B}[201~\u{1B}[A".utf8))[...]]).events
            return events.last == .key(KeyEvent(.up)) ? nil : "gave \(events)"
        }
        #expect(report == nil, "\(report ?? "")")
    }

    /// The reader flushes after 25 ms of silence. Inside a paste, a slow sender must not lose the end of it.
    @Test func flushInsideAPasteChangesNothing() {
        let report = Fuzz.run("parser paste", cases: 1500, generate: Self.stream) { bytes, random in
            let start = Array("\u{1B}[200~".utf8)
            let all = start + bytes + Array("\u{1B}[201~z".utf8)
            var parser = TerminalInputParser()
            // Only while the paste is open: after it, a flush may rightly settle a held key.
            let marker = Array("\u{1B}[201~".utf8)
            let ends = all.indices.first { all[$0...].starts(with: marker) }! + marker.count
            let cut = random.int(start.count...(ends - 1))
            var events = parser.feed(all[..<cut])
            events += parser.flush()
            events += parser.feed(all[cut...])
            events += parser.flush()
            let whole = Self.events([all[...]]).events
            return events == whole ? nil : "flush at \(cut) gave \(events), one read gave \(whole)"
        }
        #expect(report == nil, "\(report ?? "")")
    }

    /// Whole sequences of each kind, cut at every byte, joined and mutated. Each cut must give the same events as one read,
    /// and after any of them a plain key must still be read.
    @Test func truncatedAndMutatedSequencesNeverTrapOrLeavePending() {
        let whole: [[UInt8]] = [
            "\u{1B}[97;5u", "\u{1B}[57399;2:3u", "\u{1B}[1;5A", "\u{1B}[15;2~", "\u{1B}OP", "\u{1B}[<0;12;7M", "\u{1B}[<35;200;99m",
            "\u{1B}]11;rgb:ffff/0000/8080\u{7}", "\u{1B}]11;rgb:ff/00/00\u{1B}\\", "\u{1B}[200~paste \u{1B}[A\u{1B}[201~", "\u{1B}[I", "\u{1B}[O",
            "\u{1B}\u{7F}", "é", "👨‍👩‍👧",
        ].map { Array($0.utf8) }
        let report = Fuzz.run("parser truncation", cases: 3000, generate: { random in
            var bytes: [UInt8] = []
            for _ in 0..<random.int(1...6) {
                var piece = random.pick(whole)
                if random.chance(3) { piece = Array(piece[..<random.int(0...piece.count)]) }
                if random.chance(5), !piece.isEmpty { piece[random.int(0...(piece.count - 1))] = UInt8(random.int(0...255)) }
                bytes += piece
            }
            return bytes
        }) { bytes, random in
            let whole = Self.events([bytes[...]])
            if whole.pending { return "pending after flush: \(bytes)" }
            for cut in bytes.indices where Self.events([bytes[..<cut], bytes[cut...]]).events != whole.events {
                return "cut at \(cut) changed events for \(bytes)"
            }
            // Whatever came before, a key after a BEL and a paste end must still be read.
            var parser = TerminalInputParser()
            _ = parser.feed(bytes)
            _ = parser.flush()
            let after = parser.feed(Array("\u{7}\u{1B}[201~\u{1B}[B".utf8)) + parser.flush()
            if after.last != .key(KeyEvent(.down)) { return "after \(bytes) the down key was not read: \(after)" }
            return nil
        }
        #expect(report == nil, "\(report ?? "")")
    }

    /// A flush may come between any two reads, when the sender stalls. It may settle a held key early, but must not leave
    /// the parser unable to read what follows.
    @Test func flushAtAnyPointLeavesTheParserReading() {
        let report = Fuzz.run("parser flush", cases: 1500, generate: Self.stream) { bytes, random in
            var parser = TerminalInputParser()
            let cut = random.int(0...bytes.count)
            _ = parser.feed(bytes[..<cut])
            _ = parser.flush()
            if parser.hasPending { return "pending after flush at \(cut)" }
            _ = parser.feed(bytes[cut...])
            _ = parser.flush()
            // Whatever came before, a paste that ends and a key after it arrive. The BEL ends an open OSC reply.
            let after = parser.feed(Array("\u{7}\u{1B}[201~z".utf8)) + parser.flush()
            if after.last != .key(KeyEvent(.char("z"))) { return "after \(cut) then z: \(after)" }
            return nil
        }
        #expect(report == nil, "\(report ?? "")")
    }
}

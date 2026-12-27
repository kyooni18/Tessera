import Foundation

/// One rendered Markdown line: its styled spans in order, and whether its first span sits on a code panel. The span
/// boundaries matter to the wrap, which breaks a line at each run of text in a span.
public struct MarkdownLine: Equatable {
    public var spans: [ScreenLine]
    public var panel = false

    public init(spans: [ScreenLine], panel: Bool = false) {
        self.spans = spans
        self.panel = panel
    }

    public var text: String { spans.map(\.text).joined() }
}

/// An assistant's Markdown, laid out the way the Rust `markdown_lines_fit` draws it: headings with a marker, bullets,
/// quotes, rules, tables, fenced code panels with their language label, and inline emphasis, code and links, each in its
/// own style. Tables differ on purpose: see `MarkdownTable`.
public enum Markdown {
    public typealias Style = ScreenLine.Style

    static let markerStyle = Style(.accent)
    static let codeStyle = Style(.text, on: .code)
    static let inlineCodeStyle = Style(.accentHot, on: .code)
    static let labelStyle = Style(.muted, on: .code, italic: true)
    static let ruleStyle = Style(.border)
    static let quoteStyle = Style(.dim, italic: true)

    /// The rows a session's assistant text takes at `width`, as the Rust session view wraps it, each a run of styled spans.
    /// Code panels keep their background and indent when a source line wraps.
    public static func sessionRows(_ content: String, width: Int) -> [[ScreenLine]] {
        MarkdownLayout.of(content, width: width).rows
    }

    /// The parsed lines of one text at one width.
    public static func lines(_ content: String, width: Int) -> [MarkdownLine] {
        MarkdownLayout.of(content, width: width).lines
    }

    /// The lines of `content` from the byte `start`, where a block begins, and the places between its blocks where a longer
    /// version of the text can continue.
    static func parse(_ content: String, from start: Int, width: Int) -> (lines: [MarkdownLine], checkpoints: [MarkdownLayout.Checkpoint]) {
        let (source, offsets, origins) = sourceLines(content, from: start)
        var lines: [MarkdownLine] = []
        var checkpoints: [MarkdownLayout.Checkpoint] = []
        var index = 0

        /// Notes the block boundary at `index` when the text after it can no longer change the blocks before it.
        func noteCheckpoint() {
            guard index > 0, index < source.count, let raw = origins.map({ $0[index] }) ?? index, raw + 3 < offsets.count,
                  // `sourceLines` finds tables on its own and may see one across this boundary, but not at such a line.
                  !source[index].contains("|"), !isTableSeparator(source[index]) else { return }
            checkpoints.append(.init(offset: offsets[raw], decidedBy: offsets[raw + 3], lines: lines.count))
        }

        while index < source.count {
            noteCheckpoint()
            let line = source[index]

            if let fence = openingFence(line) {
                let indent = leadingWhitespace(line)
                index += 1
                let bodyStart = index
                while index < source.count && !isClosingFence(source[index], marker: fence.marker, minimum: fence.length) {
                    index += 1
                }
                let body = Array(source[bodyStart..<index])
                // Skip the closing fence; an unfinished (streaming) block simply ends.
                index += 1
                lines += codeBlock(fenceIndent: indent, label: fenceLabel(fence.info), body: body, width: width)
                continue
            }

            if index + 1 < source.count {
                if let level = setextHeadingLevel(source[index + 1]) {
                    lines.append(heading(level, trim(line)))
                    index += 2
                    continue
                }
                if let end = tableEnd(source, from: index) {
                    let table = MarkdownTable(header: line, separator: source[index + 1], rows: Array(source[(index + 2)..<end]),
                                              isOpen: end == source.count)
                    lines += table.lines(width: width)
                    index = end
                    continue
                }
            }

            if let (level, text) = atxHeading(line) {
                lines.append(heading(level, text))
                index += 1
                continue
            }

            if isHorizontalRule(line) {
                lines.append(MarkdownLine(spans: [ScreenLine("◇ ", markerStyle), ScreenLine("──────────────────────", ruleStyle)]))
                index += 1
                continue
            }

            if let (depth, quote) = blockQuote(line) {
                lines.append(MarkdownLine(spans: [ScreenLine(String(repeating: "▎ ", count: depth), ruleStyle)]
                    + inline(quote, base: quoteStyle)))
                index += 1
                continue
            }

            if let (indent, marker, body) = listItem(line) {
                let checked = marker == "☑"
                lines.append(MarkdownLine(spans: [ScreenLine(String(repeating: " ", count: indent)),
                                                  ScreenLine("\(marker) ", checked ? Style(.success) : markerStyle)]
                    + inline(body, base: checked ? Style(.muted, strike: true) : .plain)))
                index += 1
                continue
            }

            lines.append(MarkdownLine(spans: inline(line, base: .plain)))
            index += 1
        }
        return (lines, checkpoints)
    }

    /// The lines of `content` from the byte `start`, and the byte each line of the text starts at. Models write HTML line
    /// breaks into their replies: a `<br>` reads as the line break it is, not as the raw tag. In a table it breaks the line
    /// inside its cell, so the table keeps it. With such breaks, `origins` has the line of the text that a line begins, or
    /// `nil` for a line inside a table or after a break.
    private static func sourceLines(_ content: String, from start: Int) -> (lines: [String], offsets: [Int], origins: [Int?]?) {
        let utf8 = content.utf8
        let tail = content[utf8.index(utf8.startIndex, offsetBy: start)...]
        let split = ScreenText.lines(of: tail)
        let offsets = split.map { utf8.distance(from: utf8.startIndex, to: $0.startIndex) }
        let raw = split.map { String($0) }
        guard mayBreakLines(tail) else { return (raw, offsets, nil) }
        var lines: [String] = []
        var origins: [Int?] = []
        var index = 0
        while index < raw.count {
            origins.append(index)
            if let end = tableEnd(raw, from: index) {
                lines += raw[index..<end]
                index = end
            } else {
                lines += breakingLines(raw[index]).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                index += 1
            }
            origins += Array(repeating: nil, count: lines.count - origins.count)
        }
        return (lines, offsets, origins)
    }

    /// Whether `text` has a `<br` in any case, by its bytes: a search that knows about case costs more than the rest of a line.
    private static func mayBreakLines<S: StringProtocol>(_ text: S) -> Bool {
        var matched = 0
        for byte in text.utf8 {
            switch (matched, byte) {
            case (_, UInt8(ascii: "<")): matched = 1
            case (1, UInt8(ascii: "b")), (1, UInt8(ascii: "B")): matched = 2
            case (2, UInt8(ascii: "r")), (2, UInt8(ascii: "R")): return true
            default: matched = 0
            }
        }
        return false
    }

    static func breakingLines(_ text: String) -> String {
        guard mayBreakLines(text) else { return text }
        return text.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
    }

    // MARK: Blocks

    private static let codePadding = 2
    /// A no-break space: a wrapped full-width row that ends in plain spaces splits its panel, so the panel is padded with these.
    private static let panelSpace = "\u{a0}"

    private static func codeBlock(fenceIndent: Int, label: String, body rawBody: [String], width: Int) -> [MarkdownLine] {
        let body = rawBody.map { Self.expandingTabs(stripIndent($0, fenceIndent)) }
        // Keep the panel nested under its list item while leaving room for code.
        let indent = min(fenceIndent, max(0, width - 12) / 2)
        let available = max(width - indent, 1)
        let padding = available >= 16 ? codePadding : 0
        let natural = (body.map { ScreenText.columns(of: $0) } + [ScreenText.columns(of: label)]).max() ?? 0
        let panel = min(natural + padding * 2, available)
        let inner = max(panel - padding * 2, 1)

        func row(_ content: [ScreenLine], used: Int) -> MarkdownLine {
            var spans: [ScreenLine] = []
            if indent > 0 { spans.append(ScreenLine(String(repeating: " ", count: indent))) }
            spans.append(ScreenLine(String(repeating: panelSpace, count: padding), codeStyle))
            spans += content
            spans.append(ScreenLine(String(repeating: panelSpace, count: max(0, panel - (padding + used))), codeStyle))
            return MarkdownLine(spans: spans.filter { !$0.text.isEmpty }, panel: indent == 0)
        }

        let fittedLabel = ScreenText.columns(of: label) <= inner ? label : ScreenText.fit(label, inner)
        var lines = [row([ScreenLine(fittedLabel, labelStyle)], used: ScreenText.columns(of: fittedLabel))]
        for line in body {
            let spans = SyntaxHighlighter.spans(line, language: label, base: codeStyle)
            let used = spans.reduce(0) { $0 + ScreenText.columns(of: $1.text) }
            if used <= inner {
                lines.append(row(spans, used: used))
                continue
            }

            // Keep the source indent where possible, with room for at least one wide character.
            let hanging = min(line.prefix(while: { $0 == " " }).count, inner / 2, max(0, inner - 2))
            let continuation = hanging == 0 ? [] : [ScreenLine(String(repeating: panelSpace, count: hanging), codeStyle)]
            let chunks = wrapAtBoundaries(spans, firstWidth: inner, continuationWidth: inner - hanging) { $0.isBlank }
            for (index, chunk) in chunks.enumerated() {
                let prefix = index == 0 ? [] : continuation
                lines.append(row(prefix + chunk.spans, used: (index == 0 ? 0 : hanging) + chunk.used))
            }
        }
        lines.append(row([], used: 0))
        return lines
    }

    private static func expandingTabs(_ line: String) -> String {
        line.utf8.contains(UInt8(ascii: "\t")) ? line.replacingOccurrences(of: "\t", with: "    ") : line
    }

    private static func heading(_ level: Int, _ text: String) -> MarkdownLine {
        let marker = switch level {
        case 1: "◆ "
        case 2: "◇ "
        case 3: "› "
        default: "· "
        }
        let style = level <= 2 ? Style(.heading, bold: true) : Style(.text, bold: true)
        return MarkdownLine(spans: [ScreenLine(marker, markerStyle)] + inline(text, base: style))
    }

    // MARK: Block recognition

    private static func openingFence(_ line: String) -> (marker: Character, length: Int, info: String)? {
        let trimmed = trimStart(line)
        guard let marker = trimmed.first, marker == "`" || marker == "~" else { return nil }
        let length = trimmed.prefix(while: { $0 == marker }).count
        guard length >= 3 else { return nil }
        return (marker, length, trim(String(trimmed.dropFirst(length))))
    }

    private static func fenceLabel(_ info: String) -> String {
        let first = info.split(whereSeparator: { $0.isBlank }).first.map(String.init) ?? "code"
        let label = first.trimmingCharacters(in: CharacterSet(charactersIn: "{}."))
        return label.isEmpty ? "code" : label
    }

    private static func isClosingFence(_ line: String, marker: Character, minimum: Int) -> Bool {
        let trimmed = trim(line)
        let length = trimmed.prefix(while: { $0 == marker }).count
        return length >= minimum && trimmed.dropFirst(length).allSatisfy { $0.isBlank }
    }

    private static func atxHeading(_ line: String) -> (Int, String)? {
        let trimmed = trimStart(line)
        let level = trimmed.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(level), trimmed.dropFirst(level).first == " " else { return nil }
        var text = trim(String(trimmed.dropFirst(level)))
        while text.last == "#" { text.removeLast() }
        return (level, trimEnd(text))
    }

    private static func setextHeadingLevel(_ line: String) -> Int? {
        let trimmed = trim(line)
        if trimmed.isEmpty { return nil }
        if trimmed.allSatisfy({ $0 == "=" }) { return 1 }
        if trimmed.allSatisfy({ $0 == "-" }) && trimmed.count >= 3 { return 2 }
        return nil
    }

    private static func isHorizontalRule(_ line: String) -> Bool {
        // Most lines are ruled out by how they start.
        guard let start = line.first(where: { !$0.isBlank }), start == "-" || start == "*" || start == "_" else { return false }
        let compact = line.filter { !$0.isBlank }
        guard compact.count >= 3, let marker = compact.first, "-*_".contains(marker) else { return false }
        return compact.allSatisfy { $0 == marker }
    }

    private static func blockQuote(_ line: String) -> (Int, String)? {
        var rest = Substring(trimStart(line))
        var depth = 0
        while rest.first == ">" {
            depth += 1
            rest = rest.dropFirst()
            if rest.first == " " { rest = rest.dropFirst() }
        }
        return depth > 0 ? (depth, String(rest)) : nil
    }

    private static func listItem(_ line: String) -> (Int, String, String)? {
        let indent = leadingWhitespace(line)
        let trimmed = trimStart(line)
        for prefix in ["- ", "* ", "+ "] where trimmed.hasPrefix(prefix) {
            let body = String(trimmed.dropFirst(prefix.count))
            if body.hasPrefix("[ ] ") { return (indent, "☐", String(body.dropFirst(4))) }
            if body.hasPrefix("[x] ") || body.hasPrefix("[X] ") { return (indent, "☑", String(body.dropFirst(4))) }
            return (indent, "•", body)
        }
        let digits = trimmed.prefix(while: { $0.isASCII && $0.isNumber })
        guard !digits.isEmpty else { return nil }
        let rest = trimmed.dropFirst(digits.count)
        guard rest.hasPrefix(". ") || rest.hasPrefix(") ") else { return nil }
        return (indent, String(digits) + String(rest.first!), String(rest.dropFirst(2)))
    }

    private static func looksLikeTableRow(_ line: String) -> Bool {
        let trimmed = trim(line)
        return trimmed.contains("|") && !trimmed.isEmpty
    }

    /// The end of the table whose header is at `start`, or `nil` when no table starts there.
    private static func tableEnd(_ source: [String], from start: Int) -> Int? {
        guard start + 1 < source.count, looksLikeTableRow(source[start]) else { return nil }
        let separator = source[start + 1]
        guard isTableSeparator(separator) || (start + 2 == source.count && isArrivingSeparator(separator)) else { return nil }
        var end = start + 2
        while end < source.count, looksLikeTableRow(source[end]), openingFence(source[end]) == nil,
              atxHeading(source[end]) == nil, blockQuote(source[end]) == nil {
            end += 1
        }
        return end
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let cells = MarkdownTable.cells(line)
        // Without a pipe, one or two dashes are more likely a list item or text.
        let minimum = line.contains("|") ? 1 : 3
        return !cells.isEmpty && cells.allSatisfy { cell in
            var value = Substring(cell)
            while value.first == ":" { value = value.dropFirst() }
            while value.last == ":" { value = value.dropLast() }
            return value.count >= minimum && value.allSatisfy { $0 == "-" }
        }
    }

    /// Whether the last line of a streamed text is the start of a separator row, so the table does not wait for all of it.
    private static func isArrivingSeparator(_ line: String) -> Bool {
        line.contains("|") && line.allSatisfy { "|:-".contains($0) || $0.isBlank }
    }

    // MARK: Inline

    /// The spans of one line of inline Markdown: emphasis and code lose their markers, links keep their address in
    /// parentheses, and a backslash before punctuation shows the punctuation.
    public static func inline(_ text: String, base: Style = .plain) -> [ScreenLine] {
        // Most text has no markup, and then it is one span.
        guard text.utf8.contains(where: isMarkupByte) else { return text.isEmpty ? [] : [ScreenLine(text, base)] }
        return inline(Array(text), base: base)
    }

    /// Whether the byte can start something `inline` reads as more than text.
    private static func isMarkupByte(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "\\"), UInt8(ascii: "`"), UInt8(ascii: "*"), UInt8(ascii: "_"), UInt8(ascii: "~"), UInt8(ascii: "["),
             UInt8(ascii: "<"): return true
        default: return false
        }
    }

    private static let asciiPunctuation = Set("!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~")

    static func inline(_ content: [Character], base: Style) -> [ScreenLine] {
        var spans: [ScreenLine] = []
        var cursor = 0
        var plainStart = 0
        let count = content.count

        func flush(_ end: Int) {
            if plainStart < end { spans.append(ScreenLine(String(joining: content[plainStart..<end]), base)) }
        }
        func matches(_ marker: [Character], at index: Int) -> Bool {
            index + marker.count <= count && content[index..<index + marker.count].elementsEqual(marker)
        }
        func find(_ marker: [Character], from start: Int) -> Int? {
            var index = start
            while index + marker.count <= count {
                if matches(marker, at: index) { return index }
                index += 1
            }
            return nil
        }
        func inWord(_ offset: Int, _ markerLength: Int) -> Bool {
            let before = offset > 0 ? content[offset - 1] : nil
            let after = offset + markerLength < count ? content[offset + markerLength] : nil
            return (before?.isAlphabetic == true || before?.isNumeric == true) && (after?.isAlphabetic == true || after?.isNumeric == true)
        }

        while cursor < count {
            let current = content[cursor]
            // Each case below starts with one of these, and most characters are none of them.
            guard let byte = current.utf8.first, isMarkupByte(byte) else {
                cursor += 1
                continue
            }
            let next: Character? = cursor + 1 < count ? content[cursor + 1] : nil

            if current == "\\", let escaped = next, asciiPunctuation.contains(escaped) {
                flush(cursor)
                spans.append(ScreenLine(String(escaped), base))
                cursor += 2
                plainStart = cursor
                continue
            }

            if current == "`" {
                let ticks = content[cursor...].prefix(while: { $0 == "`" }).count
                let marker = Array(repeating: Character("`"), count: ticks)
                let bodyStart = cursor + ticks
                if let end = find(marker, from: bodyStart) {
                    flush(cursor)
                    var code = inlineCodeStyle
                    code.isBold = base.isBold
                    spans.append(ScreenLine(String(joining: content[bodyStart..<end]), code))
                    cursor = end + ticks
                    plainStart = cursor
                    continue
                }
            }

            if (current == "*" || current == "_") && next == current, current != "_" || !inWord(cursor, 2) {
                let bodyStart = cursor + 2
                if let end = find([current, current], from: bodyStart) {
                    flush(cursor)
                    var strong = base
                    strong.isBold = true
                    spans += inline(Array(content[bodyStart..<end]), base: strong)
                    cursor = end + 2
                    plainStart = cursor
                    continue
                }
            }

            if current == "~" && next == "~" {
                let bodyStart = cursor + 2
                if let end = find(["~", "~"], from: bodyStart) {
                    flush(cursor)
                    var struck = base
                    struck.isStruck = true
                    spans += inline(Array(content[bodyStart..<end]), base: struck)
                    cursor = end + 2
                    plainStart = cursor
                    continue
                }
            }

            if (current == "*" || current == "_") && next != current, current != "_" || !inWord(cursor, 1) {
                let bodyStart = cursor + 1
                if let end = find([current], from: bodyStart) {
                    flush(cursor)
                    var emphasis = base
                    emphasis.isItalic = true
                    spans += inline(Array(content[bodyStart..<end]), base: emphasis)
                    cursor = end + 1
                    plainStart = cursor
                    continue
                }
            }

            if current == "[", let labelEnd = find(["]", "("], from: cursor + 1) {
                let urlStart = labelEnd + 2
                if let urlEnd = find([")"], from: urlStart) {
                    flush(cursor)
                    let url = String(joining: content[urlStart..<urlEnd])
                    let label = Array(content[(cursor + 1)..<labelEnd])
                    spans += inline(label, base: linkStyle(url, base: base))
                    // The address stays readable in terminals that cannot open a link.
                    if !url.isEmpty && String(joining: label[...]) != url { spans.append(ScreenLine(" (\(url))", Style(.muted))) }
                    cursor = urlEnd + 1
                    plainStart = cursor
                    continue
                }
            }

            if current == "<", let end = find([">"], from: cursor + 1) {
                let target = String(joining: content[(cursor + 1)..<end])
                if target.hasPrefix("https://") || target.hasPrefix("http://") {
                    flush(cursor)
                    spans.append(ScreenLine(target, linkStyle(target, base: base)))
                    cursor = end + 1
                    plainStart = cursor
                    continue
                }
            }

            cursor += 1
        }
        flush(count)
        return spans
    }

    private static func linkStyle(_ url: String, base: Style) -> Style {
        var style = base
        style.foreground = .link
        style.isUnderlined = true
        style.link = url.isEmpty ? nil : url
        return style
    }

    // MARK: Wrapping

    /// The rows of one rendered line at `width` columns, as the Rust `prefixed_wrapped_line` breaks it with an empty prefix.
    /// Runs of spaces are kept, a word moves to the next row when it does not fit, and a list item's rows indent under its text.
    public static func wrap(_ line: MarkdownLine, width: Int) -> [[ScreenLine]] {
        guard width > 0 else { return [[]] }
        return unbrokenRow(line, width: width).map { [$0] } ?? brokenRows(line, width: width)
    }

    /// `wrap` for any line. The tests compare it with `unbrokenRow`, which must agree.
    static func brokenRows(_ line: MarkdownLine, width: Int) -> [[ScreenLine]] {
        let indent = continuationIndent(line, width: width)
        var rows: [[ScreenLine]] = [[]]
        var used = 0
        var hasContent = false
        var style = Style.plain

        func newRow() {
            rows.append(indent > 0 ? [ScreenLine(String(repeating: " ", count: indent))] : [])
        }
        func append(_ text: String) {
            if let last = rows[rows.count - 1].last, last.style == style {
                rows[rows.count - 1][rows[rows.count - 1].count - 1] = ScreenLine(last.text + text, style)
            } else {
                rows[rows.count - 1].append(ScreenLine(text, style))
            }
        }

        for span in line.spans {
            style = span.style
            for run in textRuns(span.text) {
                let whitespace = run.allSatisfy { $0.isBlank }
                let runWidth = ScreenText.columns(of: run)
                if whitespace {
                    if !hasContent && rows.count > 1 { continue }
                    if used + runWidth <= width {
                        append(run)
                        used += runWidth
                        hasContent = true
                    } else {
                        newRow()
                        used = indent
                        hasContent = false
                    }
                    continue
                }

                if hasContent && used + runWidth > width {
                    newRow()
                    used = indent
                    hasContent = false
                }
                if used + runWidth <= width {
                    append(run)
                    used += runWidth
                    hasContent = true
                    continue
                }

                if isURL(run) {
                    let chunks = wrapAtBoundaries([ScreenLine(run, style)], firstWidth: width - used,
                                                  continuationWidth: width - indent) { urlSeparators.contains($0) }
                    for (index, chunk) in chunks.enumerated() {
                        if index > 0 { newRow() }
                        rows[rows.count - 1] += chunk.spans
                        used = (index > 0 ? indent : used) + chunk.used
                    }
                    hasContent = true
                    continue
                }

                for character in run {
                    let cells = ScreenText.columns(of: character)
                    if used + cells > width {
                        if hasContent {
                            newRow()
                            used = indent
                            hasContent = false
                        }
                        if used + cells > width {
                            append("…")
                            used += 1
                            hasContent = true
                            break
                        }
                    }
                    append(String(character))
                    used += cells
                    hasContent = true
                }
            }
        }
        return rows
    }

    /// The one row of a line that fits, which most do, with neighbours in one style joined as `wrap` joins them.
    static func unbrokenRow(_ line: MarkdownLine, width: Int) -> [ScreenLine]? {
        var used = 0
        for span in line.spans {
            used += ScreenText.columns(of: span.text)
            if used > width { return nil }
        }
        var row: [ScreenLine] = []
        for span in line.spans where !span.text.isEmpty {
            if let last = row.last, last.style == span.style {
                row[row.count - 1] = ScreenLine(last.text + span.text, span.style)
            } else {
                row.append(span)
            }
        }
        return row
    }

    /// How far a wrapped row indents: a code panel by two, a bullet or number by its marker's width, and other lines not at all.
    private static func continuationIndent(_ line: MarkdownLine, width: Int) -> Int {
        guard let first = line.spans.first?.text else { return 0 }
        if line.panel { return min(2, max(0, width - 1)) }
        let marker = trim(first)
        let ordered = (marker.hasSuffix(".") || marker.hasSuffix(")"))
            && marker.dropLast().allSatisfy { $0.isASCII && $0.isNumber } && marker.count > 1
        let structural = marker.hasPrefix("│") || marker.hasPrefix("•") || marker.hasPrefix("☐") || marker.hasPrefix("☑") || ordered
        return structural ? min(ScreenText.columns(of: first), max(0, width - 1)) : 0
    }

    /// The runs of one span: a run of whitespace or a run of other characters.
    private static func textRuns(_ value: String) -> [String] {
        var runs: [String] = []
        var current = ""
        var whitespace: Bool?
        for character in value {
            let isSpace = character.isBlank
            if let whitespace, whitespace != isSpace {
                runs.append(current)
                current = ""
            }
            current.append(character)
            whitespace = isSpace
        }
        if !current.isEmpty { runs.append(current) }
        return runs
    }

    private static let urlSeparators = Set("/?&=-#")

    private static func isURL(_ run: String) -> Bool {
        // Includes the muted target after a link label and an autolink whose closing bracket is still streaming.
        let target = run.first == "(" || run.first == "<" ? run.dropFirst() : run[...]
        return target.hasPrefix("https://") || target.hasPrefix("http://")
    }

    private struct WrapCharacter {
        let text: Character
        let style: Style
        let columns: Int
    }

    /// Greedily uses the last boundary that fits, measuring across style changes. An oversized grapheme gets one cell
    /// with its original text still available for copying.
    private static func wrapAtBoundaries(_ spans: [ScreenLine], firstWidth: Int, continuationWidth: Int,
                                         breakAfter: (Character) -> Bool) -> [(spans: [ScreenLine], used: Int)] {
        let characters = spans.flatMap { span in
            span.text.map { WrapCharacter(text: $0, style: span.style, columns: ScreenText.columns(of: $0)) }
        }
        var rows: [(spans: [ScreenLine], used: Int)] = []
        var start = 0
        while start < characters.count {
            let limit = rows.isEmpty ? firstWidth : continuationWidth
            var end = start
            var used = 0
            var boundary: (end: Int, used: Int)?
            while end < characters.count {
                let character = characters[end]
                let columns = character.columns > limit ? 1 : character.columns
                guard used + columns <= limit else { break }
                used += columns
                end += 1
                if breakAfter(character.text) { boundary = (end, used) }
            }
            if end < characters.count, let boundary {
                (end, used) = (boundary.end, boundary.used)
            }

            var row: [ScreenLine] = []
            var text = ""
            var style = characters[start].style
            for index in start..<end {
                let character = characters[index]
                var nextStyle = character.style
                let substitute = character.columns > limit
                if substitute { nextStyle.copy.original = character.text }
                if nextStyle != style {
                    if !text.isEmpty { row.append(ScreenLine(text, style)) }
                    text = ""
                    style = nextStyle
                }
                text.append(substitute ? "…" : character.text)
                if substitute {
                    row.append(ScreenLine(text, style))
                    text = ""
                }
            }
            if !text.isEmpty { row.append(ScreenLine(text, style)) }
            if start > 0 {
                var first = row[0].style
                first.copy.joinsPrevious = true
                row[0] = ScreenLine(row[0].text, first)
            }
            if end < characters.count {
                let last = row.count - 1
                var style = row[last].style
                style.copy.joinsNext = true
                row[last] = ScreenLine(row[last].text, style)
            }
            rows.append((row, used))
            start = end
        }
        return rows
    }

    // MARK: Helpers

    private static func stripIndent(_ line: String, _ indent: Int) -> String {
        let removable = line.prefix(indent).prefix(while: { $0 == " " }).count
        return String(line.dropFirst(removable))
    }

    private static func leadingWhitespace(_ line: String) -> Int {
        line.prefix(while: { $0.isBlank }).utf8.count
    }

    static func trim(_ value: String) -> String {
        trimEnd(trimStart(value))
    }

    private static func trimStart(_ value: String) -> String {
        String(value.drop(while: { $0.isBlank }))
    }

    private static func trimEnd(_ value: String) -> String {
        var result = value
        while result.last?.isBlank == true { result.removeLast() }
        return result
    }
}

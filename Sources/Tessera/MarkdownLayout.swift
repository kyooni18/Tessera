import Foundation

/// One text laid out at one width, with what the next, longer version of the text can take over from it.
///
/// A streamed reply is drawn again after every chunk. Laying all of it out each time makes the hundredth kilobyte cost a
/// hundred times the first, so the blocks that the new text did not touch are kept.
final class MarkdownLayout: @unchecked Sendable {
    /// A place between two blocks where laying out can start again.
    struct Checkpoint {
        /// Where the next block starts, in UTF-8 bytes.
        var offset: Int
        /// The text up to here decided the blocks before `offset`. It covers three more source lines, which is as far as a
        /// block looks ahead to find its end.
        var decidedBy: Int
        /// How many lines the blocks before `offset` made.
        var lines: Int
    }

    /// The wrapped rows of some lines, and how many rows there are after each line.
    struct Rows {
        var lines: [MarkdownLine]
        var rows: [[ScreenLine]]
        var ends: [Int]
    }

    let content: String
    let width: Int
    let lines: [MarkdownLine]
    let checkpoints: [Checkpoint]
    private let lock = NSLock()
    // Under `lock`: this text's rows once somebody asked for them, and until then the rows of an earlier version.
    private var wrapped: Rows?
    private var earlier: Rows?

    /// Lays `content` out. With the layout of an earlier version of the text, only the blocks after the last one that both
    /// versions share are read again; the result is the same as without it.
    init(_ content: String, width: Int, after previous: MarkdownLayout? = nil) {
        var content = content
        content.makeContiguousUTF8()
        self.content = content
        self.width = width
        let shared = previous.flatMap { previous in
            previous.width == width ? previous.sharedCheckpoints(with: content).map { (previous, $0) } : nil
        }
        if let (previous, count) = shared, let start = previous.checkpoints[..<count].last {
            let tail = Markdown.parse(content, from: start.offset, width: width)
            lines = previous.lines[..<start.lines] + tail.lines
            checkpoints = previous.checkpoints[..<count] + tail.checkpoints.map {
                Checkpoint(offset: $0.offset, decidedBy: $0.decidedBy, lines: $0.lines + start.lines)
            }
            earlier = previous.latestRows
        } else {
            (lines, checkpoints) = Markdown.parse(content, from: 0, width: width)
        }
    }

    /// How many checkpoints also hold in `other`, or `nil` when none does.
    func sharedCheckpoints(with other: String) -> Int? {
        guard let first = checkpoints.first else { return nil }
        let common = Self.commonPrefix(content, other)
        guard first.decidedBy <= common else { return nil }
        var low = 1
        var high = checkpoints.count
        while low < high {
            let middle = (low + high + 1) / 2
            if checkpoints[middle - 1].decidedBy <= common { low = middle } else { high = middle - 1 }
        }
        return low
    }

    private static func commonPrefix(_ a: String, _ b: String) -> Int {
        a.utf8.withContiguousStorageIfAvailable { a in
            b.utf8.withContiguousStorageIfAvailable { b in
                let count = min(a.count, b.count)
                guard count > 0, let a = a.baseAddress, let b = b.baseAddress else { return 0 }
                var index = 0
                while index + 1024 <= count, memcmp(a + index, b + index, 1024) == 0 { index += 1024 }
                while index < count, a[index] == b[index] { index += 1 }
                return index
            } ?? 0
        } ?? 0
    }

    private var latestRows: Rows? {
        lock.withLock { wrapped ?? earlier }
    }

    /// The lines wrapped as `Markdown.sessionRows` gives them. A line that an earlier version had in the same place keeps
    /// its rows.
    var rows: [[ScreenLine]] {
        let (done, earlier) = lock.withLock { (wrapped, self.earlier) }
        if let done { return done.rows }
        var result = Rows(lines: lines, rows: [], ends: [])
        result.ends.reserveCapacity(lines.count)
        if let earlier {
            var same = 0
            while same < min(lines.count, earlier.lines.count), lines[same] == earlier.lines[same] { same += 1 }
            if same > 0 {
                result.ends += earlier.ends[..<same]
                result.rows += earlier.rows[..<earlier.ends[same - 1]]
            }
        }
        for index in result.ends.count..<lines.count {
            if let earlier, index > 0, index < earlier.lines.count, lines[index] == earlier.lines[index] {
                result.rows += earlier.rows[earlier.ends[index - 1]..<earlier.ends[index]]
            } else {
                var plain = lines[index]
                plain.panel = false
                result.rows += Markdown.wrap(plain, width: width)
            }
            result.ends.append(result.rows.count)
        }
        lock.withLock {
            wrapped = result
            self.earlier = nil
        }
        return result.rows
    }

    // MARK: Cache

    /// A text and a width as `NSCache` looks them up. A string as the key would be bridged to `NSString` on every lookup,
    /// which reads all of it to count its UTF-16 units, so a long reply would cost time on every key pressed.
    private final class Key: NSObject {
        let content: String
        let width: Int
        private let digest: Int

        init(_ content: String, _ width: Int) {
            var content = content
            content.makeContiguousUTF8()
            self.content = content
            self.width = width
            // The length and the two ends tell texts apart well enough, and take the same time for any text.
            var hasher = Hasher()
            hasher.combine(width)
            hasher.combine(content.utf8.count)
            for byte in content.utf8.prefix(32) { hasher.combine(byte) }
            for byte in content.utf8.suffix(32) { hasher.combine(byte) }
            digest = hasher.finalize()
        }

        override var hash: Int { digest }

        /// Byte for byte: `String.==` would also take a differently composed text, which lays out to other cells.
        override func isEqual(_ object: Any?) -> Bool {
            guard let other = object as? Key else { return false }
            return width == other.width && content.utf8.count == other.content.utf8.count
                && MarkdownLayout.commonPrefix(content, other.content) == content.utf8.count
        }
    }

    // NSCache is thread-safe; the annotation tells strict concurrency so.
    nonisolated(unsafe) private static let memo = NSCache<Key, MarkdownLayout>()
    private static let recentLock = NSLock()
    /// The texts laid out last, newest at the end: a new text may be a longer version of one of them.
    nonisolated(unsafe) private static var recent: [MarkdownLayout] = []
    private static let recentLimit = 8

    /// The layout of `content`. A transcript redraws on every key, so a reply is laid out once and reused.
    static func of(_ content: String, width: Int) -> MarkdownLayout {
        let key = Key(content, width)
        if let hit = memo.object(forKey: key) { return hit }
        let candidates = recentLock.withLock { recent }
        var previous: MarkdownLayout?
        var best = 0
        for candidate in candidates.reversed() where candidate.width == width {
            guard let count = candidate.sharedCheckpoints(with: content) else { continue }
            let offset = candidate.checkpoints[count - 1].offset
            if offset > best { (previous, best) = (candidate, offset) }
        }
        let layout = MarkdownLayout(content, width: width, after: previous)
        memo.setObject(layout, forKey: key)
        // The version this one grew from will not be drawn again. Keeping every prefix of a long reply would fill the memory.
        let replaced = previous.flatMap { commonPrefix($0.content, layout.content) == $0.content.utf8.count ? $0 : nil }
        if let replaced { memo.removeObject(forKey: Key(replaced.content, width)) }
        recentLock.withLock {
            recent.removeAll { $0 === replaced }
            recent.append(layout)
            if recent.count > recentLimit { recent.removeFirst() }
        }
        return layout
    }
}

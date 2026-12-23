import Foundation

/// A small seeded fuzzer for the tests. Each case is made from one seed, so a failure can be run again, and a failing input
/// is shrunk before it is reported.
///
/// `swift test` runs a fixed number of cases from seed 1, which takes a few seconds. For a long run:
///
///     TESSERA_FUZZ_SECONDS=120 swift test --filter Fuzz      # seconds for each fuzz test
///     TESSERA_FUZZ_SEED=4711 swift test --filter Fuzz        # start at that seed (to repeat a failure)
///
/// A trap (not a failed check) stops the process; its seed is printed by a signal handler.
package enum Fuzz {
    /// SplitMix64.
    package struct Random: RandomNumberGenerator {
        private var state: UInt64
        package init(seed: UInt64) { state = seed }
        package mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        package mutating func int(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &self) }
        package mutating func chance(_ oneIn: Int) -> Bool { int(1...oneIn) == 1 }
        package mutating func pick<T>(_ values: [T]) -> T { values[int(0...(values.count - 1))] }
    }

    /// Runs `check` over inputs from `generate`. It returns `nil`, or the report of the first failure with its input shrunk.
    package static func run<Element>(_ name: String, cases: Int, generate: (inout Random) -> [Element],
                                     check: ([Element], inout Random) -> String?) -> String? {
        let environment = ProcessInfo.processInfo.environment
        let seconds = environment["TESSERA_FUZZ_SECONDS"].flatMap(Double.init)
        let first = environment["TESSERA_FUZZ_SEED"].flatMap(UInt64.init) ?? 1
        let end = seconds.map { Date().addingTimeInterval($0) }
        CrashReport.install()
        var seed = first
        while end.map({ Date() < $0 }) ?? (seed - first < UInt64(cases)) {
            CrashReport.note(name, seed: seed)
            var random = Random(seed: seed)
            let input = generate(&random)
            // The check draws its own choices from a copy, so every shrunk input meets the same ones.
            let choices = random
            func failure(_ candidate: [Element]) -> String? {
                var random = choices
                return check(candidate, &random)
            }
            if let message = failure(input) {
                let small = shrink(input) { failure($0) != nil }
                return "\(name) failed at seed \(seed): \(failure(small) ?? message)\nshrunk input: \(String(reflecting: small))"
            }
            seed += 1
        }
        if seconds != nil { print("\(name): \(seed - first) cases from seed \(first) passed") }
        return nil
    }

    /// Removes ever smaller runs of elements while the input still fails.
    static func shrink<Element>(_ input: [Element], stillFails: ([Element]) -> Bool) -> [Element] {
        var best = input
        var size = max(1, best.count / 2)
        while true {
            var start = 0
            var removed = false
            while start < best.count {
                var candidate = best
                candidate.removeSubrange(start..<min(best.count, start + size))
                if stillFails(candidate) {
                    best = candidate
                    removed = true
                } else {
                    start += size
                }
            }
            if !removed {
                if size == 1 { return best }
                size /= 2
            }
        }
    }
}

/// Names the running case when the process traps, using only calls that are safe in a signal handler.
private enum CrashReport {
    nonisolated(unsafe) static let text = UnsafeMutablePointer<CChar>.allocate(capacity: 256)
    nonisolated(unsafe) static var length = 0
    static let lock = NSLock()
    static let installed: Void = {
        for number in [SIGTRAP, SIGILL, SIGABRT, SIGSEGV, SIGBUS] {
            signal(number) { number in
                _ = write(2, CrashReport.text, CrashReport.length)
                signal(number, SIG_DFL)
                raise(number)
            }
        }
    }()

    static func install() { _ = installed }

    /// Tests may run side by side, so the report names the latest case of each running fuzz test.
    static func note(_ name: String, seed: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        latest[name] = seed
        let report = "\nfuzz trapped; latest cases: \(latest.map { "\($0.key) seed \($0.value)" }.joined(separator: ", "))\n"
        let bytes = Array(report.utf8.prefix(256))
        for (index, byte) in bytes.enumerated() { text[index] = CChar(bitPattern: byte) }
        length = bytes.count
    }

    nonisolated(unsafe) static var latest: [String: UInt64] = [:]
}

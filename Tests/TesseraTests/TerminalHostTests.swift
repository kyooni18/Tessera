#if os(macOS)
import Darwin
import Foundation
import Testing

/// `HostFixture` in a pseudo-terminal that is not its controlling terminal, so closing it sends no SIGHUP.
private final class Fixture: @unchecked Sendable {
    let process = Process()
    private let master: Int32
    private let log = Pipe()
    private let lock = NSLock()
    private var screen = Data()
    private var said = Data()

    init(_ arguments: String...) throws {
        var master: Int32 = -1, slave: Int32 = -1
        var size = winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0)
        try #require(openpty(&master, &slave, nil, nil, &size) == 0)
        self.master = master
        // The child must not hold the side that the test closes.
        _ = fcntl(master, F_SETFD, FD_CLOEXEC)
        _ = fcntl(master, F_SETFL, O_NONBLOCK)
        let terminal = FileHandle(fileDescriptor: slave, closeOnDealloc: false)
        process.executableURL = Bundle(for: Fixture.self).bundleURL.deletingLastPathComponent().appendingPathComponent("HostFixture")
        process.arguments = arguments
        process.standardInput = terminal
        process.standardOutput = terminal
        process.standardError = log
        log.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            self?.lock.withLock { self?.said.append(data) }
        }
        try process.run()
        close(slave)
    }

    deinit {
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        log.fileHandleForReading.readabilityHandler = nil
    }

    var lines: [String] { lock.withLock { String(decoding: said, as: UTF8.self).split(separator: "\n").map(String.init) } }
    var output: String { String(decoding: screen, as: UTF8.self) }
    var ticks: [Double] { lines.filter { $0.hasPrefix("tick ") }.compactMap { Double($0.dropFirst(5)) } }

    func type(_ text: String) { _ = text.withCString { write(master, $0, strlen($0)) } }
    func hangUp() { close(master) }

    /// Reads what the program draws, as a terminal does, until `condition` holds.
    func wait(reading: Bool = true, seconds: Double = 10, for condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        var buffer = [UInt8](repeating: 0, count: 65536)
        while Date() < end {
            while reading, case let count = read(master, &buffer, buffer.count), count > 0 { screen.append(contentsOf: buffer[..<count]) }
            if condition() { return true }
            usleep(5000)
        }
        return condition()
    }
}

@Suite(.serialized) struct TerminalHostTests {
    private static let lightBackground = "\u{1B}]11;rgb:ffff/ffff/ffff\u{1B}\\"

    @Test func returnsWhenTheTerminalHasGone() throws {
        let fixture = try Fixture("tick")
        #expect(fixture.wait { fixture.ticks.count > 2 })
        fixture.hangUp()
        #expect(fixture.wait(reading: false) { !fixture.process.isRunning && fixture.lines.last == "returned" })
    }

    @Test func aKilledProgramGivesBackTheTitleAndTheScreen() throws {
        let fixture = try Fixture("nomouse")
        #expect(fixture.wait { fixture.lines.contains("draw tessera") && fixture.output.contains("\u{1B}[?2026l") })
        #expect(!fixture.output.contains("\u{1B}[?1000h"))
        #expect(!fixture.output.contains("\u{1B}[23;0t"))
        kill(fixture.process.processIdentifier, SIGTERM)
        #expect(fixture.wait { !fixture.process.isRunning })
        #expect(fixture.process.terminationReason == .uncaughtSignal)
        _ = fixture.wait(seconds: 0.2) { fixture.output.contains("\u{1B}[?1049l") }
        #expect(fixture.output.contains("\u{1B}[23;0t\u{1B}[?1049l"))
    }

    @Test(arguments: [("default", "adwaita"), ("custom", "own-dark"), ("pair", "own-light")])
    func aLightTerminalChangesOnlyThemesTheHostMayChoose(option: String, expected: String) throws {
        let fixture = try Fixture(option)
        #expect(fixture.wait { fixture.lines.contains { $0.hasPrefix("draw") } })
        fixture.type(Self.lightBackground + "x")
        #expect(fixture.wait { fixture.lines.contains { $0.hasPrefix("key") } })
        #expect(fixture.lines.last { $0.hasPrefix("draw") } == "draw \(expected)")
    }

    @Test func theClockLimitsWhatAStoppedProgramCatchesUp() throws {
        let fixture = try Fixture("tick")
        #expect(fixture.wait { fixture.ticks.count > 5 })
        kill(fixture.process.processIdentifier, SIGSTOP)
        usleep(700_000)
        let before = fixture.ticks.count
        kill(fixture.process.processIdentifier, SIGCONT)
        #expect(fixture.wait { fixture.ticks.count > before + 5 })
        // The one late call stands for all that were missed.
        #expect(fixture.ticks.max() == 0.25)

        fixture.type("s")
        #expect(fixture.wait { fixture.lines.contains { $0.hasPrefix("key") } })
        usleep(100_000)
        let stopped = fixture.ticks.count
        usleep(200_000)
        #expect(fixture.ticks.count == stopped)
    }
}
#endif

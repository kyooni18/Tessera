import Foundation

/// The terminal in raw mode, for asking it questions. It is given back on return, on `exit` and on a fatal signal.
struct RawTerminal {
    nonisolated(unsafe) private static var saved = termios()
    nonisolated(unsafe) private static var active: sig_atomic_t = 0

    init?() {
        guard isatty(STDIN_FILENO) == 1, isatty(STDOUT_FILENO) == 1, tcgetattr(STDIN_FILENO, &Self.saved) == 0 else { return nil }
        for number in [SIGTERM, SIGHUP, SIGINT, SIGQUIT, SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP] {
            signal(number) { received in
                RawTerminal.restore()
                signal(received, SIG_DFL)
                raise(received)
            }
        }
        atexit { RawTerminal.restore() }
        var raw = Self.saved
        cfmakeraw(&raw)
        Self.active = 1
        guard tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw) == 0 else { return nil }
    }

    static func restore() {
        guard active == 1 else { return }
        active = 0
        _ = tcsetattr(STDIN_FILENO, TCSAFLUSH, &saved)
    }

    /// The columns the terminal moves its cursor by for each text, or `nil` where it does not say in time.
    func widths(of texts: [String]) -> [Int?] {
        let answers = ask(texts)
        if answers.count == texts.count { return answers }
        // Some answer is missing, and nothing says which one. Ask again one at a time.
        return texts.map { text in
            let answer = ask([text])
            return answer.count == 1 ? answer[0] : nil
        }
    }

    private func ask(_ texts: [String]) -> [Int] {
        let bytes = Array(texts.map { "\r\u{1B}[2K" + $0 + "\u{1B}[6n" }.joined().utf8)
        var sent = 0
        while sent < bytes.count {
            let count = bytes[sent...].withUnsafeBytes { write(STDOUT_FILENO, $0.baseAddress!, $0.count) }
            if count < 0 && errno != EINTR && errno != EAGAIN { return [] }
            sent += max(0, count)
        }
        var reply: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 4096)
        while reply.count(where: { $0 == UInt8(ascii: "R") }) < texts.count {
            var descriptor = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
            guard poll(&descriptor, 1, 2000) > 0 else { break }
            let count = read(STDIN_FILENO, &buffer, buffer.count)
            guard count > 0 else { break }
            reply += buffer[0..<count]
        }
        // ESC [ row ; column R
        return String(decoding: reply, as: UTF8.self).split(separator: "R").compactMap {
            $0.split(separator: ";").last.flatMap { Int($0) }.map { $0 - 1 }
        }
    }
}

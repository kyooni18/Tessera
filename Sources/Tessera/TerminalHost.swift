import Foundation
import TesseraTerminal

/// Runs a full-screen terminal program: owns the terminal session, a serial queue, and the draw loop. Input events and
/// redraw requests are handled on `queue`, so a program that touches its state only from `queue` needs no locks. Hosts
/// the VT backend only; there is no curses fallback.
public final class TerminalHost: @unchecked Sendable {
    public enum Response: Sendable { case none, redraw, quit }

    /// All handling and drawing runs here. Hop onto it (`queue.async`) from file watchers and timers.
    public let queue = DispatchQueue(label: "tessera.host")
    public var theme: Theme

    private let environment: [String: String]
    private let title: String?
    private var session: TerminalSession?
    private var renderer = TerminalRenderer(colorDepth: .trueColor)
    private var redrawPending = false
    private var finished = DispatchSemaphore(value: 0)
    private var render: ((Int, Int) -> ScreenCanvas)?
    private var handle: ((TerminalEvent) -> Response)?
    private var stopped = false

    public init(title: String? = nil, theme: Theme = .dark, environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.title = title
        self.theme = theme
        self.environment = environment
    }

    /// Takes the terminal, draws, and blocks until `handle` answers `.quit` or `quit()` is called. Throws when the
    /// standard streams are not a terminal.
    public func run(handle: @escaping (TerminalEvent) -> Response, render: @escaping (_ width: Int, _ height: Int) -> ScreenCanvas) throws {
        self.handle = handle
        self.render = render
        renderer = TerminalRenderer(colorDepth: ColorDepth.detect(environment: environment))
        let session = try TerminalSession.start(environment: environment) { [weak self] event in
            self?.queue.async { self?.receive(event) }
        }
        self.session = session
        if let title { session.write(TerminalIntegration.title(title)) }
        queue.async { self.draw() }
        finished.wait()
        session.stop()
        self.session = nil
    }

    /// Asks for a redraw; requests made before the draw happens share one. Safe from any thread.
    public func redraw() {
        queue.async {
            guard !self.redrawPending else { return }
            self.redrawPending = true
            self.queue.async { self.draw() }
        }
    }

    /// Ends `run`. Safe from any thread.
    public func quit() {
        queue.async { self.finish() }
    }

    private func finish() {
        guard !stopped else { return }
        stopped = true
        finished.signal()
    }

    private func receive(_ event: TerminalEvent) {
        guard !stopped, let handle else { return }
        switch event {
        case .background(let color):
            let isLight = color.luminance > 0.5
            if isLight != theme.isLight { theme = isLight ? .light : .dark; renderer.invalidate() }
            draw()
        case .resize:
            renderer.invalidate()
            draw()
        default:
            switch handle(event) {
            case .none: break
            case .redraw: draw()
            case .quit: finish()
            }
        }
    }

    private func draw() {
        redrawPending = false
        guard !stopped, let session, let render else { return }
        let size = session.size
        let canvas = render(size.columns, size.rows)
        let frame = theme.frame(of: canvas, monochrome: renderer.colorDepth == .none)
        session.write(renderer.render(frame, cursor: nil))
    }
}

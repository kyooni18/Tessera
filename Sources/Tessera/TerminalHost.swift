import Foundation
import TesseraTerminal

/// Runs a full-screen terminal program: owns the terminal session, a serial queue, and the draw loop. Input events and
/// redraw requests are handled on `queue`, so a program that touches its state only from `queue` needs no locks. Hosts
/// the VT backend only; there is no curses fallback.
public final class TerminalHost: @unchecked Sendable {
    public enum Response: Sendable { case none, redraw, quit }

    /// All handling and drawing runs here. Hop onto it (`queue.async`) from file watchers and timers.
    public let queue = DispatchQueue(label: "tessera.host")
    /// What the canvas is drawn in. When the terminal reports its background, the host changes it to the other one of
    /// `themes` if that suits the background better. A theme that is neither of them is the program's own and stays.
    public var theme: Theme
    /// The themes the host chooses between when the terminal reports its background.
    public var themes: (light: Theme, dark: Theme) = (.light, .dark)
    /// Whether `run` returns when the terminal has gone and no input can come any more, as it does by default. A program
    /// that keeps running draws to nobody, and has to call `quit()` itself.
    public var finishesWhenInputCloses = true

    private let environment: [String: String]
    private let title: String?
    private let mouse: Bool
    private var session: TerminalSession?
    private var renderer = TerminalRenderer(colorDepth: .trueColor)
    private var redrawPending = false
    private var finished = DispatchSemaphore(value: 0)
    private var render: ((Int, Int) -> ScreenCanvas)?
    private var handle: ((TerminalEvent) -> Response)?
    private var stopped = false
    private var clock: Clock?
    /// Whether `run` has taken the terminal. Like the clock, it is touched only on `queue`.
    private var running = false

    /// The interval `tick` asked for, and the timer that keeps it while the host runs.
    private struct Clock {
        let interval: TimeInterval
        let limit: TimeInterval
        let handle: (TimeInterval) -> Response
        var timer: DispatchSourceTimer?
        var last = DispatchTime.now()
    }

    /// Without `mouse` the terminal keeps the mouse, so the user can select text as usual. An `environment` with `NO_COLOR`
    /// set draws without colour.
    public init(title: String? = nil, theme: Theme = .dark, environment: [String: String] = ProcessInfo.processInfo.environment,
                mouse: Bool = true) {
        self.title = title
        self.theme = theme
        self.environment = environment
        self.mouse = mouse
    }

    /// A host with a light and a dark theme of the program's own. It draws in the dark one until the terminal has said that
    /// its background is light.
    public convenience init(title: String? = nil, themes: (light: Theme, dark: Theme),
                            environment: [String: String] = ProcessInfo.processInfo.environment, mouse: Bool = true) {
        self.init(title: title, theme: themes.dark, environment: environment, mouse: mouse)
        self.themes = themes
    }

    /// Takes the terminal, draws, and blocks until `handle` answers `.quit` or `quit()` is called. Throws when the
    /// standard streams are not a terminal.
    public func run(handle: @escaping (TerminalEvent) -> Response, render: @escaping (_ width: Int, _ height: Int) -> ScreenCanvas) throws {
        self.handle = handle
        self.render = render
        renderer = TerminalRenderer(colorDepth: ColorDepth.detect(environment: environment))
        let session = try TerminalSession.start(environment: environment, mouse: mouse) { [weak self] event in
            guard let self else { return }
            self.queue.async { self.receive(event) }
        } onInputClosed: { [weak self] in
            guard let self else { return }
            self.queue.async { if self.finishesWhenInputCloses { self.finish() } }
        }
        self.session = session
        if let title { session.write(TerminalIntegration.title(title)) }
        queue.async {
            self.running = true
            self.startClock()
            self.draw()
        }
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

    /// Calls `handle` on `queue` every `interval` seconds while the host runs, for a program that moves by itself. It gets the
    /// seconds since the call before, and answers as an event handler does: `.redraw` when something moved. A call that
    /// comes late stands for the ones that were missed, but never for more than `limit` seconds, so a computer that slept or
    /// a terminal that stalled does not make the program leap. The limit is a quarter of a second, or two intervals if that
    /// is longer, unless it is given. There is one clock: a second `tick` replaces the first. Safe from any thread, before
    /// `run` or during it.
    public func tick(every interval: TimeInterval, limit: TimeInterval? = nil, _ handle: @escaping @Sendable (_ elapsed: TimeInterval) -> Response) {
        // A millisecond is as fine as a terminal can use; a day keeps the arithmetic of the timer in range.
        let interval = interval.isFinite ? min(86_400, max(0.001, interval)) : 86_400
        queue.async {
            self.clock?.timer?.cancel()
            self.clock = Clock(interval: interval, limit: limit ?? max(0.25, interval * 2), handle: handle)
            self.startClock()
        }
    }

    /// Ends the calls `tick` asked for, so a program that is paused does not wake the computer. Safe from any thread.
    public func stopTicking() {
        queue.async {
            self.clock?.timer?.cancel()
            self.clock = nil
        }
    }

    /// Gives the terminal back to the shell and stops the process, as Ctrl+Z does elsewhere; `run` reads that key as any
    /// other. After `fg` it takes the terminal again and draws. No tick counts the time in between. Safe from any thread.
    public func suspend() {
        queue.async {
            guard self.running, !self.stopped, let session = self.session else { return }
            session.suspend()
            self.clock?.last = .now()
            self.renderer.invalidate()
            self.draw()
        }
    }

    /// Ends `run`. Safe from any thread.
    public func quit() {
        queue.async { self.finish() }
    }

    private func finish() {
        guard !stopped else { return }
        stopped = true
        clock?.timer?.cancel()
        clock = nil
        finished.signal()
    }

    private func startClock() {
        guard running, !stopped, let interval = clock?.interval else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .nanoseconds(Int(interval * 1e8)))
        timer.setEventHandler { [weak self] in self?.pass() }
        clock?.timer = timer
        clock?.last = .now()
        timer.resume()
    }

    private func pass() {
        guard !stopped, let clock else { return }
        let now = DispatchTime.now()
        self.clock?.last = now
        respond(clock.handle(min(clock.limit, Double(now.uptimeNanoseconds - clock.last.uptimeNanoseconds) / 1e9)))
    }

    private func respond(_ response: Response) {
        switch response {
        case .none: break
        case .redraw: draw()
        case .quit: finish()
        }
    }

    private func receive(_ event: TerminalEvent) {
        guard !stopped, let handle else { return }
        switch event {
        case .background(let color):
            let isLight = color.luminance > 0.5
            if isLight != theme.isLight, theme == themes.light || theme == themes.dark {
                theme = isLight ? themes.light : themes.dark
                renderer.invalidate()
            }
            draw()
        case .resize:
            renderer.invalidate()
            draw()
        default:
            respond(handle(event))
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

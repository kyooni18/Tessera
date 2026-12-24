import Foundation
import Tessera
import TesseraTerminal

// The program TerminalHostTests runs in a pseudo-terminal. It says what happens on standard error, a line each. Arguments:
// `tick` for a clock, `custom` or `pair` for themes of its own, `nomouse`.
@Sendable func say(_ line: String) { FileHandle.standardError.write(Data((line + "\n").utf8)) }

func theme(_ id: String, like builtin: String) -> Theme { Theme(id: id, base: Theme.builtinBases[builtin]!) }

let options = Set(CommandLine.arguments.dropFirst())
let mouse = !options.contains("nomouse")
let own = (light: theme("own-light", like: "adwaita"), dark: theme("own-dark", like: "nord"))
let host = options.contains("pair") ? TerminalHost(title: "fixture", themes: own, mouse: mouse)
    : TerminalHost(title: "fixture", theme: options.contains("custom") ? own.dark : .dark, mouse: mouse)
if options.contains("tick") {
    host.tick(every: 0.02) { elapsed in
        say("tick \(elapsed)")
        return .redraw
    }
}

nonisolated func run(_ host: TerminalHost) throws {
    try host.run(handle: { event in
        guard case .key(let key) = event else { return .none }
        say("key \(key.code)")
        switch key.code {
        case .char("z"): host.suspend()
        case .char("s"): host.stopTicking()
        case .char("q"): return .quit
        default: break
        }
        return .none
    }, render: { width, height in
        say("draw \(host.theme.id)")
        return ScreenCanvas(width: width, height: height)
    })
}
try run(host)
say("returned")

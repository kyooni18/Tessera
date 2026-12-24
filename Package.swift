// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tessera",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [
        // Terminal I/O: raw mode, input parsing, a diffing renderer, clipboard and window integration. Foundation only.
        .library(name: "TesseraTerminal", targets: ["TesseraTerminal"]),
        // Screen kit: styled cells and canvases, text fitting, selection, an editor buffer, Markdown, and themes.
        .library(name: "Tessera", targets: ["Tessera"]),
    ],
    targets: [
        .target(name: "TesseraTerminal"),
        .target(name: "Tessera", dependencies: ["TesseraTerminal"]),
        // Draws the README's sample screens. It is not a product, so packages that use Tessera never build it.
        .executableTarget(name: "TesseraSample", dependencies: ["Tessera", "TesseraTerminal"]),
        // Measures frames: `swift run -c release TesseraBenchmark`. It is not a product either.
        .executableTarget(name: "TesseraBenchmark", dependencies: ["Tessera", "TesseraTerminal"]),
        // Asks a real terminal how wide it draws things: docs/terminal-widths.md. It is not a product either.
        .executableTarget(name: "TesseraProbe", dependencies: ["Tessera", "TesseraTerminal"]),
        // The seeded fuzzer the tests share. It is not a product either.
        .target(name: "FuzzSupport", path: "Tests/FuzzSupport"),
        .testTarget(name: "TesseraTerminalTests", dependencies: ["TesseraTerminal", "FuzzSupport"]),
        // A program the tests run in a pseudo-terminal. It is not a product either.
        .executableTarget(name: "HostFixture", dependencies: ["Tessera", "TesseraTerminal"], path: "Tests/HostFixture"),
        .testTarget(name: "TesseraTests", dependencies: ["Tessera", "FuzzSupport", "HostFixture"]),
    ]
)

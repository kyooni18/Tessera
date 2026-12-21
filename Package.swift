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
        .testTarget(name: "TesseraTerminalTests", dependencies: ["TesseraTerminal"]),
        .testTarget(name: "TesseraTests", dependencies: ["Tessera"]),
    ]
)

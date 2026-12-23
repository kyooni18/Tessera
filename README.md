# Tessera

A small, dependency-free Swift terminal UI toolkit, extracted from Yeet's TUI.

- **TesseraTerminal** — raw-mode terminal session, input parser (kitty keys, SGR mouse, bracketed paste), a diffing
  truecolor renderer, clipboard (OSC 52) and window title / notification sequences. Foundation only.
- **Tessera** — the screen kit on top: `ScreenLine`/`ScreenCanvas` styled cell grids (wide-character aware), text fitting,
  mouse selection, a multiline `TextBuffer` with undo, Markdown and syntax highlighting, and a themeable role→colour `Theme`.

Screens paint into a `ScreenCanvas` using style roles (`.accent`, `.muted`, …); a `Theme` turns a canvas into a
`TerminalFrame`; `TerminalRenderer` writes only what changed.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/sample-dark.svg">
  <img alt="A sample Tessera screen: a task list, progress bars, and Markdown with highlighted code" src="docs/sample-light.svg">
</picture>

## Screens as SVG

`SVGRenderer` draws a `TerminalFrame` as an SVG image, so a screen can be seen without a terminal:

```swift
let svg = SVGRenderer(theme: .dark).render(Theme.dark.frame(of: canvas), cursor: TerminalCursor(row: 2, column: 4))
```

The pictures above are [dark](docs/sample-dark.svg) and [light](docs/sample-light.svg) output of `Sources/TesseraSample`.
Regenerate both with:

```sh
swift run TesseraSample docs
```

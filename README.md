# Tessera

A small, dependency-free Swift terminal UI toolkit, extracted from Yeet's TUI.

- **TesseraTerminal** — raw-mode terminal session, input parser (kitty keys, SGR mouse, bracketed paste), a diffing
  truecolor renderer, clipboard (OSC 52) and window title / notification sequences. Foundation only.
- **Tessera** — the screen kit on top: `ScreenLine`/`ScreenCanvas` styled cell grids (wide-character aware), text fitting,
  mouse selection, a multiline `TextBuffer` with undo, Markdown and syntax highlighting, and a themeable role→colour `Theme`.

Screens paint into a `ScreenCanvas` using style roles (`.accent`, `.muted`, …); a `Theme` turns a canvas into a
`TerminalFrame`; `TerminalRenderer` writes only what changed.

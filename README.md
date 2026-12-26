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
  <img alt="A sample Tessera screen: a task list, progress bars, and Markdown with highlighted code and a table" src="docs/sample-light.svg">
</picture>

## Running a program

`TerminalHost` owns the terminal, the queue everything runs on, and the draw loop:

```swift
let host = TerminalHost(title: "Clock", themes: (light: .light, dark: myDark), mouse: false)
host.tick(every: 0.05) { elapsed in model.advance(elapsed) ? .redraw : .none }
try host.run(handle: { model.handle($0) }, render: { width, height in model.draw(width, height) })
```

- **Themes.** When the terminal reports its background, the host changes between its two `themes`, which are `.light` and
  `.dark` unless you give your own. A `theme` that is neither of the two is left alone.
- **Clock.** `tick` is for programs that move by themselves. It gives the seconds since the last call, limited so that a
  sleeping computer or a stopped process does not cause a leap. `stopTicking()` while nothing moves. Without `tick` there is
  no timer.
- **Mouse.** `mouse: false` leaves the mouse to the terminal, so text can be selected as usual.
- **Ending.** `run` returns when the terminal has gone, even when no signal says so, unless `finishesWhenInputCloses` is
  false. A program with its own `TerminalSession` learns of it through `onInputClosed`.
- **Suspending.** Ctrl+Z arrives as a key; answer it with `host.suspend()`.
- **No colour.** `NO_COLOR` in the `environment` draws without colour. For a test or a picture,
  `theme.frame(of: canvas, monochrome: true).downsampled(to: .none)` is the same frame.

`DotCanvas` draws lines in braille dots, eight to a cell, and lays them over a `ScreenCanvas`.

[What the first outside program asked for](docs/deadstick-notes.md) lists what was changed for it, and what was not.

## Hidden characters

Text from a model or a file cannot reorder a screen or hide in it. Bidirectional controls, zero-width characters, tags and
other characters that draw nothing show as `�` in a column of their own, as control characters do. Copying a selection
gives the original text, and links percent-encode them. Characters that shape their neighbours stay as they are: joiners in
emoji, Persian and Indic text, variation selectors, flags, jamo and combining marks (up to eight on a letter). A tab is four
blank columns. Emoji such as ❤️ and 1️⃣ take two columns; the renderer places the cell after one itself, so a terminal that
measures it differently cannot shift the row.

Widths were compared with Apple Terminal and Ghostty, character by character. [What they say](docs/terminal-widths.md) has the
table, the limits, and how to ask another terminal.

## Markdown tables

`Markdown` lays a table out as a whole: columns are measured in terminal cells and aligned as the separator row says. When a
table is too wide, its widest columns shrink and wrap inside their cells. When even that is unreadable, each row becomes a
block of `header: value` lines. A table that is still being streamed is drawn from the start of its separator row.

## Frame cost

```sh
swift run -c release TesseraBenchmark          # every scenario; add a word to run some, such as `scroll`
```

It needs no terminal, and prints the processor time of each stage of a frame, the bytes written and the speed of the input
parser. Later numbers, and what was done to get them, are in [docs/performance.md](docs/performance.md). Medians on a Mac with
an Apple M4 Pro (macOS 27.4, Swift 6.4.4), 2026-12-24. "Start" is commit `11441eb`, before hidden-character
display and table layout; "before" is `1c5818c`, with them; "after" adds kept Markdown blocks and moved rows.

| scenario | start ms | before ms | after ms | before bytes | after bytes |
|---|---:|---:|---:|---:|---:|
| same frame again, 200x60 | 0.67 | 0.69 | 0.54 | 22 | 22 |
| one typed character, 200x60 | 0.68 | 0.67 | 0.56 | 89 | 89 |
| scroll one row, 80x24 | 0.18 | 0.18 | 0.17 | 3705 | 288 |
| scroll one row, 200x60 | 0.79 | 0.81 | 0.80 | 10544 | 927 |
| scroll one row, 400x120 | 2.53 | 2.65 | 2.79 | 21527 | 1008 |
| Hangul and emoji, first 200x60 | 1.45 | 1.92 | 1.76 | 28507 | 28507 |
| answer streamed to 100 KB | 15.5 | 19.1 | 0.82 | 7213 | 5094 |
| one typed character, 100 KB above | 13.4 | 13.1 | 0.36 | 70 | 70 |
| whole 100 KB answer, not seen | 29.8 | 36.7 | 24.9 | 22 | 22 |
| table streamed to 300 rows | 3.1 | 5.5 | 3.6 | 4079 | 1519 |
| table of 500 rows, not seen | 9.5 | 16.5 | 10.6 | 22 | 22 |

Finding a moved page costs a little processor time on very large screens and saves most of the bytes, which is what is felt
over ssh. `TerminalRenderer.movesRows = false` turns it off. A table is still laid out whole as it grows.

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

## Fuzz tests

`swift test` runs a few thousand seeded random inputs through the input parser, wrapping, Markdown tables, drawing and
selection. A failure prints its seed and a shrunk input. For a longer run, give each fuzz test a number of seconds, and
repeat one with its seed:

```sh
TESSERA_FUZZ_SECONDS=120 swift test --filter 'Fuzz|Replay'
TESSERA_FUZZ_SEED=15617 swift test --filter Fuzz
```

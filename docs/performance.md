# Performance

```sh
swift run -c release TesseraBenchmark          # every scenario; add a word to run some, such as `resize`
```

The benchmark needs no terminal. It generates its input, prints processor time for each stage of a frame and the speed of the
input parser, and ends each row with a digest of everything that scenario gave out (every byte sent to the terminal, or every
event read). A change that is only meant to be faster leaves every digest as it was.

## 2026-12-26

Apple M4 Pro, macOS 27.4, Swift 6.4.4. "Before" is commit `54fda54` measured with the same benchmark. Medians per frame, from one
run each on a Mac that was also doing other work, so read differences under 10% as noise. All digests are the same before
and after.

| scenario | before ms | after ms |
|---|---:|---:|
| same frame again, 200x60 | 1.06 | 0.76 |
| same frame again, 400x120 | 3.85 | 2.62 |
| scroll one row, 200x60 | 1.48 | 1.17 |
| build log, 200x60, 40 new lines a frame | 1.72 | 1.38 |
| one typed character, 100 KB of transcript above | 0.67 | 0.35 |
| answer streamed to 100 KB | 1.40 | 0.99 |
| table streamed to 300 rows | 5.58 | 4.20 |
| code block streamed to 1000 lines | 8.69 | 4.95 |
| whole 100 KB answer, not seen | 36.8 | 25.7 |
| table of 500 rows, not seen | 16.1 | 11.7 |
| resize with 100 KB of transcript | 35.2 | 24.3 |

What the profile (`sample`) showed, and what changed:

- Every lookup in the Markdown layout cache copied the whole text into an `NSString` key, and hashing it walked all of it.
  The key is now an object that keeps the Swift string and hashes its length and ends. Laying out an unchanged 100 KB reply
  went from 0.18 ms to under 0.01 ms, on every frame and for each reply on screen.
- `Theme.frame(of:)` copied every canvas cell to read two of its fields. It reads them in place.
- Markdown asked Unicode properties about plain spaces and letters, made a string without whitespace of every line to see
  whether it was a rule, built each highlighted token through a runtime type check, and searched code lines without tabs for
  tabs to replace.

The input parser was not changed. It reads 15 to 65 MB of 1 MB inputs a second, far above what a keyboard or mouse sends; a
pasted megabyte takes about 24 ms once.

What is left in layout is mostly Swift walking text by grapheme cluster. A code block that is still arriving is highlighted
again from its first line on every chunk, so its cost grows with its length; keeping the finished lines of an open block is
the next step if that is ever felt.

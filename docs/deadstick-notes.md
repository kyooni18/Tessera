# What the first outside program asked for

Deadstick, an animated full-screen flight game, was the first program written against Tessera by somebody else. Its notes,
written against `ffc85d0`, had twelve points. Each was checked in the source; points 4 and 5 were also reproduced in a
pseudo-terminal. All twelve were true.

| | Point | Verdict |
|---:|---|---|
| 1 | A custom theme is lost when the terminal reports its background | Fixed. The host changes only between its `themes`; any other theme stays. |
| 2 | No clock | Added: `TerminalHost.tick(every:limit:)` and `stopTicking()`. |
| 3 | Nothing smaller than a cell | Added: `DotCanvas`, after Deadstick's own `Plot`, with a layer to say which mark gives a shared cell its style. |
| 4 | Closed input ends the reader silently | Fixed. `run` returns, and `TerminalSession.start` takes `onInputClosed`. It is not a `TerminalEvent`, because a new case would break every program that switches over all of them, as Yeet does. |
| 5 | The emergency restore keeps the window title | Fixed. The signal handler writes the bytes of the normal exit, prepared beforehand, so the two cannot differ again. |
| 6 | Mouse reporting is always on | Added: `mouse: false`, on the host and the session. |
| 7 | No plain rendering in public | Added: `TerminalFrame.downsampled(to:)`, and the same on `TerminalColor`. |
| 8 | `.dim` is brighter than `.muted` | Documented. Other colours would change every program's look. |
| 9 | Styles are roles only | Not changed. New roles would break a `switch` over all of them, and `Theme.Base` already lets a program give the syntax roles colours and meanings of its own. The documentation says so. |
| 10 | `writeRight` takes a `Rect` | Added: `writeRight(_:row:in:)` with a range of columns. |
| 11 | Reading a cell outside the canvas traps | Fixed. It gives a blank cell. |
| 12 | Key releases are not reported | Not changed. It takes another kitty mode, a phase on every key event and a choice to turn it on, since a program that does not know releases would act twice on a key. Apple Terminal reports none, so programs would still need controls that hold a value. Worth doing when a program needs it. |

A program that relied on the host replacing its own dark theme with a light one now has to pass both: `TerminalHost(themes:)`.
Deadstick does rely on it, and stays dark on a light terminal until it does so.

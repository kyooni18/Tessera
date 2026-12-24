# How wide terminals draw things

`ScreenText.columns` has to agree with the terminal, or a row shifts. These are answers from two terminals, taken on
2026-12-24 on macOS 27.4: Apple Terminal 2.15 (its "Basic" profile) and Ghostty 1.4.0. Each text was written at the start
of a line, and the terminal was asked where its cursor was (`CSI 6 n`).

39,624 texts were asked: the chosen ones below, every assigned character from U+00A0 to U+323AF that is not a control or for
private use, and every combining mark on an `a`. Of the large blocks of ideographs, Tangut and Hangul syllables, one in 97
was asked. The terminals and Tessera give the same width for 39,480. The other 144 are all characters after which the
renderer places the next cell itself (`TerminalRenderer.hasDisputedWidth`), so they do not shift the row.

## Chosen texts

Bold is a terminal that differs from Tessera. Hidden characters were measured as Tessera draws them, with `�`.

| kind | text | code points | Tessera | Apple Terminal | Ghostty |
|---|---|---|---:|---:|---:|
| ASCII | a ~ | `61`, `7E` | 1 | 1 | 1 |
| ASCII | Hello | `48 65 6C 6C 6F` | 5 | 5 | 5 |
| Korean | 한 한 가 ㅎ ᄒ ꥠᅡ | `D55C`, `1112 1161 11AB`, `1100 1161`, `314E`, `1112`, `A960 1161` | 2 | 2 | 2 |
| Korean | 한글 | `D55C AE00` | 4 | 4 | 4 |
| Korean | ᅡ | `1161` | 1 | 1 | 1 |
| CJK | 漢 あ ア Ａ 「 が が ｶﾞ 𠮷 ㋿ | `6F22`, `3042`, `30A2`, `FF21`, `300C`, `304C`, `304B 3099`, `FF76 FF9E`, `20BB7`, `32FF` | 2 | 2 | 2 |
| CJK | ｱ | `FF71` | 1 | 1 | 1 |
| Ambiguous width | · … — “ ① → × ± ° § α Я ■ ● ★ ☆ ♥ ※ � ❯ ✓ ⏎ | `B7`, `2026`, `2014`, `201C`, `2460`, `2192`, `D7`, `B1`, `B0`, `A7`, `3B1`, `42F`, `25A0`, `25CF`, `2605`, `2606`, `2665`, `203B`, `FFFD`, `276F`, `2713`, `23CE` | 1 | 1 | 1 |
| Emoji | 🚀 ✅ ⌚ 🫠 🟢 🥹 🛜 🫩 | `1F680`, `2705`, `231A`, `1FAE0`, `1F7E2`, `1F979`, `1F6DC`, `1FAE9` | 2 | 2 | 2 |
| Text symbols | ❤ ☀ ✈ ⚠ ℹ ▶ © 🖥 🌶 🏷 🅰 🕹 | `2764`, `2600`, `2708`, `26A0`, `2139`, `25B6`, `A9`, `1F5A5`, `1F336`, `1F3F7`, `1F170`, `1F579` | 1 | 1 | 1 |
| Selector 16 | ❤️ | `2764 FE0F` | 2 | **1** | 2 |
| Selector 16 | ☀️ | `2600 FE0F` | 2 | **1** | 2 |
| Selector 16 | ✈️ | `2708 FE0F` | 2 | **1** | 2 |
| Selector 16 | ⚠️ | `26A0 FE0F` | 2 | **1** | 2 |
| Selector 16 | ℹ️ | `2139 FE0F` | 2 | **1** | 2 |
| Selector 16 | ▶️ | `25B6 FE0F` | 2 | **1** | 2 |
| Selector 16 | ©️ | `A9 FE0F` | 2 | **1** | 2 |
| Selector 16 | 🖥️ | `1F5A5 FE0F` | 2 | **1** | 2 |
| Selector 16 | 🌶️ | `1F336 FE0F` | 2 | **1** | 2 |
| Selector 16 | 🕹️ | `1F579 FE0F` | 2 | **1** | 2 |
| Selector 16 | 🚀️ | `1F680 FE0F` | 2 | 2 | 2 |
| Selector 15 | ⌚︎ | `231A FE0E` | 2 | 2 | **1** |
| Selector 15 | ❤︎ | `2764 FE0E` | 1 | 1 | 1 |
| Selector 15 | 🚀︎ | `1F680 FE0E` | 2 | 2 | 2 |
| Keycaps | 1⃣ | `31 20E3` | 1 | **2** | 1 |
| Keycaps | 1️⃣ #️⃣ | `31 FE0F 20E3`, `23 FE0F 20E3` | 2 | 2 | 2 |
| Flags | 🇰 | `1F1F0` | 2 | **1** | 2 |
| Flags | 🏴󠁧󠁢󠁳󠁣󠁴󠁿 | `1F3F4 E0067 E0062 E0073 E0063 E0074 E007F` | 2 | **8** | 2 |
| Flags | 🏳️‍🌈 | `1F3F3 FE0F 200D 1F308` | 2 | **4** | 2 |
| Flags | 🇰🇷 🇺🇸 | `1F1F0 1F1F7`, `1F1FA 1F1F8` | 2 | 2 | 2 |
| Skin tones | 👍🏽 | `1F44D 1F3FD` | 2 | **4** | 2 |
| Skin tones | ☝🏽 | `261D 1F3FD` | 2 | **3** | **1** |
| Skin tones | 🤝🏿 | `1F91D 1F3FF` | 2 | **4** | 2 |
| Skin tones | 🏽 | `1F3FD` | 2 | 2 | 2 |
| Joined emoji | 👨‍👩‍👧 | `1F468 200D 1F469 200D 1F467` | 2 | **8** | 2 |
| Joined emoji | 👩‍💻 | `1F469 200D 1F4BB` | 2 | **5** | 2 |
| Joined emoji | ❤️‍🔥 | `2764 FE0F 200D 1F525` | 2 | **4** | 2 |
| Joined emoji | 🐻‍❄️ | `1F43B 200D 2744 FE0F` | 2 | **4** | 2 |
| Joined emoji | 🧑🏽‍🚀 | `1F9D1 1F3FD 200D 1F680` | 2 | **7** | 2 |
| Combining marks | é à́̂ กิ שָ ́ ẹ̈ | `65 301`, `61 300 301 302`, `E01 E34`, `5E9 5B8`, `301`, `1EB9 308` | 1 | 1 | 1 |
| Joining scripts | می‌خواهم | `645 6CC 200C 62E 648 627 647 645` | 7 | **8** | 7 |
| Joining scripts | ක්‍ය | `D9A DCA 200D DBA` | 2 | **3** | 2 |
| Joining scripts | क س | `915`, `633` | 1 | 1 | 1 |
| Joining scripts | का क्ष नि தி กำ | `915 93E`, `915 94D 937`, `928 93F`, `BA4 BBF`, `E01 E33` | 2 | 2 | 2 |
| Joining scripts | سلام | `633 644 627 645` | 4 | 4 | 4 |
| Box drawing | ─ │ ┌ ╭ █ ░ ▏ ⠿  🭰 | `2500`, `2502`, `250C`, `256D`, `2588`, `2591`, `258F`, `283F`, `E0B0`, `1FB70` | 1 | 1 | 1 |
| Hidden, as drawn | see code points | `202E`, `2066`, `200B`, `FEFF`, `2060`, `E0041`, `AD`, `3164` | 1 | 1 | 1 |
| Hidden, as drawn | see code points | `61 200D` | 2 | 2 | 2 |
| Hidden, as drawn | see code points | `9` | 4 | 4 | 4 |

## Differences in the sweep

| code points | what | count | Tessera | Apple Terminal | Ghostty |
|---|---|---:|---:|---:|---:|
| `488`-`489`, `1ABE`, `20DD`-`20E4`, `A670`-`A672` | enclosing marks, on an `a` | 13 | 1 | **2** | 1 |
| `115F` | Hangul filler | 1 | 2 | 2 | **0** |
| `2E3A`-`2E3B` | two-em and three-em dash | 2 | 1 | 1 | **2** |
| `D7B0`-`D7FB` | old Hangul vowels and finals, drawn on `◌` | 72 | 1 | **2** | 1 |
| `16D63`-`16D6A` | Kirat Rai vowel signs | 5 | 1 | 1 | **0** |
| `1F1E6`-`1F1FF` | half a flag | 26 | 2 | **1** | 2 |

## What the measurement changed

- Pictographs that are text by default (🖥, 🌶, 🏷) take one column. Tessera gave them two.
- Wide characters outside the common blocks (Tangut, Kana supplements, hexagrams, vertical forms, old Hangul initials) take
  two. Tessera gave them one.
- An Indic or Thai letter with a spacing part (का, क्ष, नि, กำ) takes two. Tessera gave it one, and Ghostty erased the
  letter when the next cell was drawn over its second half.
- Apple Terminal draws the parts of a joined emoji beside each other, over the cells that follow. When such an emoji changes,
  the renderer now draws those cells again, even if they did not change themselves.

## Pictures

`TesseraProbe frames` draws six scenarios twice: change by change, as an application does, and then whole. They cover
scrolling mixed Markdown, painting over wide characters, clearing them, changing an emoji with text after it, wide characters
in the last columns, and 60 random changes. Window pictures of the two were the same in both terminals, for all six. With the
repair of the last point above switched off, Apple Terminal lost the text after a changed emoji; Ghostty did not need it.

This shows that drawing changes ends in the same screen as drawing everything. The limits below apply to both.

## Limits

- Apple Terminal shows only the first part of a joined emoji, an emoji with a skin tone, or the flag of Scotland: 👨‍👩‍👧 is a
  man, ☝🏽 has no skin tone, the flag is black. The rest is covered by the cells after it.
- In the last two columns there is no room for a character to grow. Ghostty shows ❤️ and ⚠️ as text symbols there, 1️⃣ in
  pieces, and only the first letter of का and กำ.
- A cell holds at most two columns, so a cluster of three or more spacing letters is cut.
- Only these two versions were asked. A terminal with ambiguous characters set to wide (`·`, `…`, `─`) will shift rows.

## Asking another terminal

Run these inside the terminal to ask:

```sh
swift run TesseraProbe widths widths.tsv
swift run TesseraProbe frames some-directory
```

The first writes a line for each text: group, code points, Tessera's columns, the terminal's columns, and `placed` when the
renderer places the next cell. The second writes the name of each picture to `some-directory/ready` and waits up to a minute
for that file to be deleted: take the picture, then delete it. The directory has to exist.

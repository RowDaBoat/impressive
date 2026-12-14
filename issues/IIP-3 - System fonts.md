# IIP-3 - System fonts
**Status:** Closed


## Problem
Characters the app's fonts lack draw as tofu unless the app passes fallback fonts to `newAtlas`.
The example passed macOS font paths only, so Japanese, Chinese and Korean text drew as tofu on Linux.

Han characters take a different form per region ([IIP-2](IIP-2%20-%20Language%20detection%20from%20text.md)).
Linux ships CJK fonts as `.ttc` collections with one face per region, and the atlas only read the first face (Japanese).


## Solution
- `fontFace(data, face, sizes)` picks a face in a collection. `font` keeps face 0.
- When the app's fonts, language chains and fallbacks lack a character, the atlas borrows it from a system font, a port of Majestic's `fallbackfonts`:
  - Linux: fontconfig, loaded at run time, lists the installed fonts that have the character, ranked with the language's own families first (`Noto Sans CJK SC` for Chinese), then regular upright sans faces.
  - Windows: per-language font files in `%WINDIR%\Fonts`.
  - macOS: the Hiragino, Apple SD Gothic Neo and Arial Unicode files the example used.
- Han characters and CJK punctuation take the `language` style property (`zh`, `zh-TW`, `zh-Hant`, `zh-HK`, `ja`, `ko`), else the locale's CJK language, else Simplified Chinese. Kana take Japanese faces, hangul Korean ones.
- A system font file is read the first time a character needs it, once, and its faces share it.
- On by default. `newAtlas(systemFonts = false)` turns it off.


## Notes
- Private use characters are never borrowed: each font puts its own icons there.
- Faces stb_truetype can't draw are skipped: CFF2 outlines, bitmap-only emoji fonts.
- The Windows and macOS lists are untested.

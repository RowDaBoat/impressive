# IIP-2 - Language detection from text
**Status:** Closed


## Problem
Han characters are shared by Chinese, Japanese and Korean, but each region draws some of them differently (`直`, `骨`).
Impressive picks the regional form through the inherited `language` style property, which selects a fallback chain from `newAtlas(languages = ...)`.

Majestic picks the form from the text itself: Japanese when a title has kana, Korean when it has hangul, otherwise the locale's CJK language.
Impressive does not detect languages, so Majestic has to set `language` on every node that shows user content.

```nim
ui.text(title, [rowTitle], [language detectLanguage(title)])
```

Done per visible title per frame, this costs a scan of every title every frame, on top of shaping.


## Solution
Leave detection in the app for now. Majestic sets `language` per text, caching `detectLanguage` per title if profiling shows the need.

Revisit if more apps need it: a library-side hook (`chooser: proc (text, style): seq[Font]`, called only when a rune is missing from the main font, cached per text, font and language) was considered and dropped.


## Notes
- Browsers and engines (Godot, Flutter) select by a language tag or the locale, not by inspecting text.
- A glyph is cached per source font, so both regional forms of a character can be on screen at once.


## Resolution
Detection stays in the app, as the issue proposed. Impressive selects the regional form from the inherited `language` property only, and apps set it per text (`[language "ja"]`), caching `detectLanguage` per title if profiling shows the need. A library-side hook stays dropped; reopen it if more apps need one.

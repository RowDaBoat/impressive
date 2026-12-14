# IIP-12 - Long text widens its ancestors
**Status:** Open


## Bug
A box measures its children's full content, and `shrink` defaults to 0, so one long text widens every ancestor that doesn't shrink, past the window, even when the text itself shrinks with an ellipsis:

```nim
ui.box([], [grow 1, gap 8]):
  ui.box([], [width 200]): discard
  ui.box([], [grow 1, shrink 1, direction Direction.column]):
    ui.box([], [gap 6]):
      ui.text(veryLongLine, [grow 1, shrink 1])
  ui.box([], [width 200]): discard
```

In an 800 pixels wide window the middle box comes out 3876 pixels wide and the last box starts at 4092. Adding `shrink 1` to the outer box fixes it, so every ancestor up to the root has to shrink.


## Fix
Measure a text that can shrink and shows an ellipsis (or any box with `overflow hidden`) at no more than its minimum, as CSS does with `min-width: 0`, so that its full width doesn't push its ancestors. Making `shrink` default to 1, as in CSS, would also stop it, with a larger change to existing layouts.

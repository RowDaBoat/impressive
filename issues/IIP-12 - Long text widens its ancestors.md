# IIP-12 - Long text widens its ancestors
**Status:** Closed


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
`horizontalOverflow`, `verticalOverflow` and `overflow` style properties, with the values `spill`, `clip`, `fit`, `scroll`, `scrollAlways` and `scrollHidden`. A box that fits on an axis is measured at its minimum there (`minWidth` or `minHeight`, 0 by default), so its content doesn't push its ancestors, and its parent sizes it by stretch or grow, within its min and max. A scrolling box that fits on an axis sizes its children to its view on that axis. Adding `horizontalOverflow fit` to the middle box keeps the outer box inside the window. An explicit `width` or `height` still wins.

Inferring it from clipping or an ellipsis, as CSS does with `min-width: 0`, was dropped: scroll box viewports, text inputs and tab strips clip too, and some of them rely on their content's width.

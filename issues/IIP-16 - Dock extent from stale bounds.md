# IIP-16 - Dock extent from stale bounds
**Status:** Open


## Bug
A split beside the central leaf switches from its ratio to a fixed `extent` the first frame its box has bounds (`adoptExtent`), computed from the box's size in the previous frame. When the app replaces the layout (a "reset layout" after a splitter was dragged), the boxes keep their ids, so the new layout's extent comes from the old layout's sizes:

```nim
# frame N: the user drags the root splitter 120 pixels left
# frame N + 1:
layout = initialLayout()
```

The root split takes its ratio back, but the split under it adopts an extent from its box's dragged size, 120 pixels too wide, and the central leaf stays that much narrower than with the same layout at startup.


## Fix
Adopt an extent from the bounds of the frame the layout is laid out in, not the previous one: compute it from the parent's size after the ratio applies, or keep extents unset until a layout has been laid out once with its own ratios.

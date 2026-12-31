# IIP-17 - Modals open in the corner
**Status:** Open


## Bug
A modal with a size opens at the top left corner instead of the center, unless its window was also built while closed:

```nim
var confirm = WindowState(open: false, size: vec2(400, 300))

if confirm.open:
  ui.window(confirm, "Delete track?", [modal true]):
    ui.text("Its clips go too.")
```

`centerOnOpen` in `widgets/windows.nim` tells that a modal has just opened from its record in `windowRecords`, which fails in three ways:
- A window without a record reads as open: `getOrDefault(title)` returns a `WindowState`, whose `open` defaults to true.
- A record outlives its window, so a modal built only while open stays recorded as open, and isn't centered when it opens again.
- A modal opened again with a new `WindowState` has a different position than its record, which passes for one the app chose.

A modal without a size is centered by the layout the first time. It then keeps its measured size, so reopening it has the same problem: in a window that was resized meanwhile, it opens off center.


## Fix
Center a modal when it wasn't shown in the previous frame (its id is not in `previousBounds`), whatever its record says. Keep a position the app chose: one that differs from the record and isn't `(0, 0)`, which means not set, as it already does for `size`.

Reading a missing record as closed is not enough: it only fixes the first opening.

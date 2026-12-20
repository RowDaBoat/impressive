# IIP-8 - Virtualized lists
**Status:** Closed


## Requirement
Apps need lists of thousands of rows (a file's entries, a log) that stay fast: `ui.list` runs its body for every row and lays out every child each frame, so a 10,000 row list costs 10,000 boxes per frame even though a few dozen are in view.


## Solution
A long variant of `ui.list`, `ui.longList`, over the app's items and a fixed row height, that:
- Runs its body for the rows in view, plus a few of overscan, and stands in for the rest with spacers so the scroll range and the scroll bar match the full list.
- Keeps `Selection[T]` whole: selected items, ranges and keyboard moves work across rows that are not built.
- Scrolls the row a key move lands on into view, built or not.

```nim
ui.longList(selection, offset, items, 24, row):
  ui.selectableLabel(selection, items[row], items[row])
```

Rows must be as tall as the row height, and the list has no gap between rows.


## References
- [IIP-10 - Selectable list items](IIP-10%20-%20Selectable%20list%20items.md)


## Resolution
`ui.longList(selection, offset, items, rowHeight, row)` in `widgets/selections.nim`. It runs its body only for the rows in view, plus two rows of overscan, with spacers before and after so the scroll range and thumb match the full list. `Selection[T]` is given every item, so ranges, select all and the keyboard (arrows, Home, End) work across rows that are not built, and a key move scrolls its row into view. Rows must be `rowHeight` tall and the list has no gap. The example's Lists window shows a 10,000 row list.

Dragging a selection past the list's edge does not scroll it.

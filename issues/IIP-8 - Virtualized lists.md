# IIP-8 - Virtualized lists
**Status:** WIP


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

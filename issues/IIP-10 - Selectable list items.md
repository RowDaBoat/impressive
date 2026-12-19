# IIP-10 - Selectable list items
**Status:** Closed


## Requirement
Apps need list rows that can be selected with the pointer and the keyboard.


## Solution
A selectable item widget:
- A row that shows hover and selection through classes and reports clicks.
- Keyboard moves (up, down, page up, page down, home, end) between the items of its list.


## Resolution
- `Selection[T]` is app-owned: an ordered seq of the app's keys, the last one is the anchor. `multiple` turns multi selection on.
- `ui.selectList(selection, offset): body` is a clipped scroll box and one Tab stop.
- `ui.selectable(selection, item): body` is a row with its own UI, keyed by `item`. A press on its empty space selects it, a press on a focusable control inside it does not.
- Click selects, Cmd (macOS) or Ctrl+click toggles, Shift+click adds the range from the last selection, dragging over rows selects a range.
- Up, down, page up, page down, home and end move the selection without wrapping, Shift extends or shrinks it, Cmd/Ctrl+A selects all, Space selects, Enter and double click set `activated`.
- Rows show the `selected` state selector.
- Ranges and select all only cover the rows built in the previous frame, see IIP-8.


## References
- [IIP-8 - Virtualized lists](IIP-8%20-%20Virtualized%20lists.md)

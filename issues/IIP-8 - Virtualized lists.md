# IIP-8 - Virtualized lists
**Status:** Open


## Requirement
Apps need lists of thousands of rows (a file's entries, a log) that stay fast: a scroll box builds and lays out every child each frame.


## Solution
A list widget over a row count and a row height that:
- Calls back for the rows in view only.
- Keeps the scroll offset.
- Scrolls a given row into view.


## References
- [IIP-10 - Selectable list items](IIP-10%20-%20Selectable%20list%20items.md)

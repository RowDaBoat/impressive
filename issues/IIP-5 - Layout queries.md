# IIP-5 - Layout queries
**Status:** Open


## Requirement
Apps need to know where a box was laid out: to size content they draw themselves to a box, to know how many rows of a list fit, to scroll a row into view, and to map the pointer to a value along a box.


## Solution
A public query on a handle, e.g. `ui.rect(handle): tuple[position, size: Vec2]`, giving the box's position and size from the last layout in logical pixels, and its content size for scroll boxes.

# IIP-5 - Layout queries
**Status:** Closed


## Requirement
Apps need to know where a box was laid out: to size content they draw themselves to a box, to know how many rows of a list fit, to scroll a row into view, and to map the pointer to a value along a box.


## Solution
A public query on a handle, e.g. `ui.rect(handle): tuple[position, size: Vec2]`, giving the box's position and size from the last layout in logical pixels, and its content size for scroll boxes.


## Resolution
`ui.area(handle)` returns an `Area` with `position`, `size` and `content`, in logical pixels, from the last completed layout.
`content` is the scrollable content size, zero for boxes that do not scroll.
It is a slim public view of the internal `Bounds`, which also holds clipping and curve data.
A handle that was not laid out last frame, such as a box that is new this frame, returns zeros.

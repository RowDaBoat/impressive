# IIP-7 - Render viewport
**Status:** Open


## Requirement
Apps need to draw with their own renderer inside the UI (a 3D view, a video), in a box laid out like any other, at the box's size in physical pixels and without lagging behind a resize.


## Solution
A viewport box that gives the app its size in physical pixels for the frame being drawn, and either:
- A callback that draws into the box's area during rendering, with the viewport and scissor set.
- A managed render target the app draws into before the UI is drawn, shown in the box.


## References
- [IIP-5 - Layout queries](IIP-5%20-%20Layout%20queries.md)

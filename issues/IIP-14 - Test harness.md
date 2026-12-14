# IIP-14 - Test harness
**Status:** Open


## Requirement
UI tests need to find boxes by their text or class and act on them, without coordinates that break with any layout change. Feeding `Event`s to `ui.frame` drives a UI without a window, but nothing public says where a box is.


## Solution
- Queries over the last frame's boxes, e.g. `ui.find(text = "Play")` and `ui.find(class = sliderClass)`, giving their handles and rectangles.
- Helpers that make the events for a click, a drag, a scroll and typed text at a box.


## References
- [IIP-5 - Layout queries](IIP-5%20-%20Layout%20queries.md)
- [IIP-6 - Pointer position](IIP-6%20-%20Pointer%20position.md)

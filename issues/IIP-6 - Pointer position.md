# IIP-6 - Pointer position
**Status:** Closed


## Requirement
Apps need the pointer's position to drag inside their own content: orbiting or panning a camera, scrubbing a timeline, drawing. `Handle` tells whether a box is pressed or held, not where the pointer is.


## Solution
- `ui.mousePosition: Vec2`, in logical pixels.
- `handle.dragDelta: Vec2`, how far the pointer moved this frame while the box is held, and optionally where it was pressed.


## Resolution
- `ui.mousePosition`, in logical pixels. It is `(-inf, -inf)` until the first move.
- `handle.dragDelta(button = left)`, how far the pointer moved this frame while the box is held with that button. Several moves in one frame add up. Zero when not held.
- `handle.pressPoint(button = left)`, where the held button was pressed.

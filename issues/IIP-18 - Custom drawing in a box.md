# IIP-18 - Custom drawing in a box
**Status:** Open


## Requirement
Apps need to draw content that isn't made of boxes, inside a box laid out like any other: a timeline's clips, a ruler, a graph's grid and wires, a level meter. Boxes can stand in for it, but they cost more: 1,000 overlapping clips took 2.3 to 4.3 ms to build as boxes, and 0.6 to 1.2 ms added straight to the draw list.

`ui.frame` returns its `DrawList`, but what an app appends to it paints over everything, menus and tooltips included. To paint at a box's place, the app has to give the box a transparent image, find that image's command in the list and move its own commands behind it, which depends on how the list is ordered.


## Solution
A canvas box, whose content the app draws with lines, rects, quads, images and text, in logical pixels from the box's corner:
- Painted at the box's place in the draw order, and clipped by it and its ancestors, so floating layers cover it.
- Drawn after layout, with the box's size in the frame being drawn, so it doesn't lag behind a resize.
- Images take a range of uvs, so one texture can hold many pictures.
- Text uses the atlas' fonts, and can be cut with an ellipsis at a width.

Hit testing inside the canvas stays in the app, with `ui.area` and `ui.mousePosition`.


## References
- [IIP-7 - Render viewport](IIP-7%20-%20Render%20viewport.md), for apps that draw with their own renderer.
- [IIP-11 - Placing children at points of a box](IIP-11%20-%20Placing%20children%20at%20points%20of%20a%20box.md), for content made of boxes.

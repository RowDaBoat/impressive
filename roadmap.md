# Roadmap

## Core
- [x] Draw list: contiguous vertex, index and command buffers
- [x] OpenGL 3.3 renderer and GLSL shaders
- [x] GLFW platform: mouse movement and buttons, size, framebuffer size, DPI scale
- [x] Boxes: background, rounded corners, borders, anti-aliasing
- [x] Nested boxes
- [x] Text rendering with stb_truetype
- [x] Multiple fonts, first one is the default
- [x] Fonts baked at several sizes, scaled down from the nearest larger size, else up
- [x] DPI-aware atlas
- [x] Style property lists
- [x] Hover and active states
- [x] Classes
- [x] Themes: rules, selectors (and, child), specificity
- [x] Flexbox layout: direction, justify, align, align self, grow, shrink, gap
- [x] Padding, margin, border
- [x] Text widget
- [x] Button
- [x] Mouse hover, press and click
- [x] ID stack and keyed scopes
- [x] Clipping (scissor) and Overflow
- [x] Text wrapping
- [x] Wrapping limited to N lines
- [x] Text ellipsis
- [x] 9-Slices
- [x] Styled line renderer (bezier) with mouse interaction
- [x] Layers and z-order for overlays (popups, menus, tooltips, dropdowns)
- [x] Disabled state for a whole subtree
- [x] Text Input

## Input Widgets
- [x] Interaction states per mouse button: hovered, pressed, held, clicked, mouse down and up, scroll
- [x] Mouse wheel
- [x] Right and middle mouse buttons
- [x] Shortcuts
  - Text fields handle ctrl+a, c, x, v, z and ctrl+shift+z themselves; shortcuts for the app remain.
- [x] Character input
- [x] Double and triple click
- [x] Mouse cursor shapes
- [x] Clipboard: get and set text through platform-provided hooks, also usable by the app
- [x] Drag threshold
- [x] Drag and drop: sources, targets, payloads, peek before accepting

## Text
- [x] Any Unicode codepoint, baked on demand
- [x] Font fallback (CJK, other scripts)
- [x] System fonts as the last fallback, with regional CJK faces
- [x] Color emoji
- [x] Growing atlas

## Widgets
- [x] Buttons
- [x] Scrollbars
- [x] ScrollBox
- [x] Image
- [x] Slider
- [x] Vertical slider
- [x] Progress bar
- [x] Checkbox
- [x] Radio Button
- [x] Window
- [x] Tab bar
- [x] Docking, with programmatic layout

## Optimization
- [x] CSS-like rule matching
- [x] Full text shaping
- [x] Text drawing
- [x] Allocations

## More Widgets
- [x] Combo / dropdown
- [x] Tooltips
- [x] Popups and modals
- [x] Color Picker
  - Add RGB and RGBA vector fields once Arkl1te's vector input lands.
- [x] Docking layout persistence
- [x] Collapsing headers
- [x] Menu bar, menus, submenus, menu items (check, radio, shortcut)
- [x] Separators (plain and with text)
- [x] Context menus
- [x] Focus ring, menus, tabs, and Tab navigation
- [x] Selection and selectable list items
- [x] Hyperlink
- [x] Tidy up the example.

## More Input Widgets
- [x] Multi-line text area
- [x] Text field word selection (double click, word drag)
- [x] Text field undo and redo
- [x] Text field drag to move the selection
- [x] Selectable labels: `selectable` style property, with copy
- [x] Text field chips
- [x] Stepper
- [x] Float, Int, Vector, Matrix input
- [x] Drag-to-scrub numeric input (scalar, 2, 3, 4 components)
- [x] Number field with math expressions
- [x] Number field with a fill bar

## More style
- [x] Tinted icons: `tint` on an icon button colors its icon
- [x] Layer compositing: offscreen layers, in a parent's layout or floating, that nest
- [x] Linear and Projection Transforms, on layers, windows and the base
  - Layers scaled above 1 are magnified, so their text softens; rendering them at a higher resolution remains.
- [x] Backdrop blur: `backdropBlur` on layers and windows blurs the UI and the app's drawing below them, with an optional offset that shifts what is seen through
  - `backdropMask(image)` limits it to an image's alpha, for any shape.
  - Inside a faded or transformed layer it only blurs that layer's content; reaching what is under the layer remains.
- [x] Blur filter: `blur` on layers, windows and the base blurs their own content
- [x] Box shadows: `boxShadow(offset, blur, color)` outwards and `innerBoxShadow(offset, blur, color)` inwards, on any box
- [x] Opacity, on layers, windows and the base
- [x] Min and max width and height
- [x] Click-through
- [x] Content shadows: `contentShadow(offset, blur, color)` outwards and `innerContentShadow(offset, blur, color)` inwards, on layers, windows and the base, following the shape of their content
- [x] Gradients (four corners): `gradient(topLeft, topRight, bottomRight, bottomLeft)` on any box
- [x] Feathered edges
- [x] Border style: solid, dashed, dotted
- [x] Text alignment: `textAlign TextAlign.center`, also `left` and `right`, for every line of a text in its box
- [x] Line height: `lineHeight 24` in pixels or `lineHeight 150.percent` of the font size, also in text areas
- [x] Percentage sizes: `width 50.percent`, `width auto` to unset, also on `height` and the min and max sizes, of the parent's area minus its gaps
- [x] Aspect ratio: `aspectRatio 16 / 9`, one size follows the other, also for images sized with percentages
- [x] Absolute positioning with anchors: `anchored(vec2(1, 0), pivot, offset)` places a box on a point of its parent, out of the flow, `anchored auto` to unset
- [x] Cursor: `cursor pointerCursor` on any box, its children follow it, and widgets' own cursors can be overridden
- [ ] Clipping (stencil), [IIP-17](issues/IIP-17%20-%20Clipping%20masks.md)
- [x] Docking
  - [x] Remove the special "central area" case
  - [x] Double click on separators, or on the edges of the layout, creates a space between them, for the full line on the outer side, or for one panel on the inner side
  - [x] Make sure multiple windows can pass panels to each other: panels dropped on a floating window share it, as tabs or splits
- [ ] Unify fill bars with progress bars.
- [ ] Some vector and matrix fields are not draggable, is that optional?
- [ ] Steppers should have `-` and `+` buttons next to each other.

## Even More widgets
- [ ] Gizmos
- [ ] Node editor
- [ ] Background and foreground draw layers
- [ ] Plots: line, shaded, bars, legends, axes
- [ ] Custom drawing: lines, rects, quads and images inside a box
- [ ] Add support for creating windows for menus overflowing the main window.
- [x] Add support for dragging and dropping from and to the OS.

## Later
- [ ] Test harness: find nodes by text, simulate input

## Platforms
- [ ] Windy
- [ ] SDL3

## Renderers
- [ ] Vulkan
- [ ] Direct3D

## Multi-window
- [ ] Native windows
- [ ] Toggle between single window and multi-window

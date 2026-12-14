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

## Input
- [x] Interaction states per mouse button: hovered, pressed, held, clicked, mouse down and up, scroll
- [x] Mouse wheel
- [x] Right and middle mouse buttons
- [ ] Keyboard: key down, pressed and released, full key set
  - Text fields brought key down events for editing, navigation and their shortcuts; key up, the other keys and per-key queries remain.
- [ ] Modifiers: shift, ctrl, alt, super
  - Key and mouse button events carry them; queries for the app remain.
- [ ] Shortcuts
  - Text fields handle ctrl+a, c, x, v, z and y themselves; shortcuts for the app remain.
- [x] Character input
- [x] Double and triple click
- [ ] Drag threshold
- [ ] Mouse cursor shapes
- [x] Clipboard: get and set text through platform-provided hooks, also usable by the app
- [ ] Drag and drop: sources, targets, payloads, peek before accepting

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
  - Rules are read in place and indexed by their first selector class, with per-rule state sets.
- [x] Full text shaping
  - Shapes are cached by font, size, language and text, and carry their glyphs and kerning for drawing; resolved glyphs are cached per font and size.
- [x] Text drawing
  - Glyph quads go through a draw list fast path.
- [ ] Allocations
  - Nodes are read in place, shape buffers are sized up front, and style lookups reuse their candidate and entry buffers; per-frame tables remain.

## More Widgets
- [ ] Stepper
- [ ] Per-id persistent state (open/closed, scroll offsets, sizes)
- [ ] Focus and Selection
- [ ] Focus ring and Tab navigation
- [ ] Settings persistence (window and dock layout)
- [ ] Tooltips
- [ ] Float, Int, Vector, Matrix input
- [ ] Drag-to-scrub numeric input (scalar, 2, 3, 4 components)
- [ ] Number field with math expressions
- [x] Multi-line text area
- [x] Text field word selection (double click, word drag)
- [x] Text field undo and redo
- [x] Text field drag to move the selection
- [x] Selectable labels: `selectable` style property, with copy
- [ ] Text field chips
- [ ] Color Picker
- [ ] Menu bar, menus, submenus, menu items (check, radio, shortcut)
- [ ] Context menus
- [ ] Popups and modals
- [ ] Combo / dropdown
- [ ] Selectable list items
- [ ] Collapsing headers
- [ ] Separators (plain and with text)
- [ ] Hyperlink

## More style
- [ ] Tinted icons
- [ ] Linear and Projection Transforms
- [ ] Clipping (stencil)
  - Clip to rounded corners, then drop the example's `radius(7, 7, 0, 0)` on `windowTitleClass` (collapsed windows still show square bottom corners).
- [ ] Blur
- [ ] Blur filter
- [ ] Drop shadow
- [ ] Gradients (four corners)
- [ ] Feathered edges
- [ ] Border style: solid, dashed, dotted
- [ ] Opacity
- [ ] Transitions
- [ ] Text alignment and line height
- [x] Min and max width and height
- [ ] Percentage sizes
- [ ] Aspect ratio
- [ ] Absolute positioning with anchors
- [ ] Cursor property
- [x] Click-through

## Even More widgets
- [ ] Custom drawing: lines, rects, quads and images inside a box
- [ ] Background and foreground draw layers
- [ ] Gizmos
- [ ] Node editor
- [ ] Plots: line, shaded, bars, legends, axes

## Later
- [ ] Test harness: find nodes by text, simulate input

## Platforms
- [ ] Windy
- [ ] SDL3

## Renderers
- [ ] Vulkan
- [ ] Direct3D

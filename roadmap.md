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
- [ ] Text wrapping
- [ ] Text wrapping limited to N lines
- [ ] Text ellipsis
- [ ] Text Input
- [ ] 9-Slices
- [ ] Styled line renderer (bezier) with mouse interaction
- [ ] Layers and z-order for overlays (popups, menus, tooltips, dropdowns)
- [ ] Disabled state for a whole subtree
- [ ] Drag and drop: sources, targets, payloads, peek before accepting
- [ ] Per-id persistent state (open/closed, scroll offsets, sizes)
- [ ] Settings persistence (window and dock layout)

## Input
- [ ] Keyboard: key down, pressed and released, full key set
- [ ] Modifiers: shift, ctrl, alt, super
- [ ] Shortcuts
- [ ] Character input
- [ ] Mouse wheel
- [ ] Right and middle mouse buttons
- [ ] Double and triple click
- [ ] Drag threshold
- [ ] Mouse cursor shapes
- [ ] Clipboard: get and set text through platform-provided hooks, also usable by the app

## Text
- [ ] Any Unicode codepoint, baked on demand
- [ ] Font fallback (CJK, other scripts)
- [ ] Color emoji
- [ ] Growing atlas

## Widgets
- [ ] Icon button
- [ ] Scrollbars
- [ ] ClipBox
- [ ] Image
- [ ] Slider
- [ ] Vertical slider
- [ ] Stepper
- [ ] Progress bar
- [ ] Checkbox
- [ ] Radio Button
- [ ] Focus and Selection
- [ ] Focus ring and Tab navigation
- [ ] Window
- [ ] Docking, with programmatic layout
- [ ] Tooltips
- [ ] Float, Int, Vector, Matrix input
- [ ] Drag-to-scrub numeric input (scalar, 2, 3, 4 components)
- [ ] Number field with math expressions
- [ ] Multi-line text area
- [ ] Text field word selection (double click, word drag)
- [ ] Text field chips
- [ ] Color Picker
- [ ] Menu bar, menus, submenus, menu items (check, radio, shortcut)
- [ ] Context menus
- [ ] Popups and modals
- [ ] Combo / dropdown
- [ ] Selectable list items
- [ ] Tab bar
- [ ] Tree nodes
- [ ] Collapsing headers
- [ ] Separators (plain and with text)
- [ ] Hyperlink

## Icons
- [ ] Vector icons (SVG paths) rasterized into the atlas
- [ ] Tinted icons

## More style
- [ ] Linear and Projection Transforms
- [ ] Clipping (stencil)
- [ ] Blur
- [ ] Blur filter
- [ ] Drop shadow
- [ ] Gradients (four corners)
- [ ] Feathered edges
- [ ] Border style: solid, dashed, dotted
- [ ] Opacity
- [ ] Transitions
- [ ] Text alignment and line height
- [ ] Min and max width and height
- [ ] Percentage sizes
- [ ] Aspect ratio
- [ ] Absolute positioning with anchors
- [ ] Cursor property
- [ ] Click-through

## More widgets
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

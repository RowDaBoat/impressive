import std/algorithm
import std/hashes
import std/macros
import std/sets
import std/tables
import std/unicode
import vmath
import chroma
import impressive/drawlist
import impressive/style
import impressive/text
import impressive/layout
import impressive/theme
import impressive/image
import impressive/curve
import impressive/colr
import impressive/icons

export vmath
export chroma
export drawlist
export style
export theme
export image
export icons
export curve.Anchor, curve.AnchorKind, curve.Knot, curve.anchor, curve.knot
export layout.Placement
export colr.ColorGlyph, colr.ColorRasterizer, colr.colrRasterizer
export text.Atlas, text.Font, text.FontId, text.newAtlas, text.add, text.remove, text.attach, text.font, text.toSize, text.`==`

type
  MouseButton* = enum
    left, right, middle

  EventKind* = enum
    mouseMove, mouseDown, mouseUp, mouseScroll

  Event* = object
    case kind*: EventKind
    of mouseMove:
      position*: Vec2
    of mouseDown, mouseUp:
      button*: MouseButton
    of mouseScroll:
      delta*: Vec2

  ButtonState = object
    down: bool
    pressed: bool
    released: bool
    pressPosition: Vec2

  Mouse = object
    position: Vec2
    scroll: Vec2
    buttons: array[MouseButton, ButtonState]

  Id* = Hash

  Handle* = object
    id: Id
    node: int
    hovered: bool
    scrollDelta: Vec2
    pressedButtons: set[MouseButton]
    heldButtons: set[MouseButton]
    clickedButtons: set[MouseButton]
    downButtons: set[MouseButton]
    upButtons: set[MouseButton]
    dismissedButtons: set[MouseButton]
    changed: bool
    checked: bool
    closed: bool
    front: bool

  Orientation* = enum
    horizontal, vertical

  ScrollbarVisibility* = enum
    automatic, always, never

  ScrollFrame* = object
    root: Handle
    body: Handle
    viewport: Handle
    offset: Vec2
    content: Vec2
    view: Vec2
    horizontalBar: bool
    verticalBar: bool

  WindowState* = object
    position*: Vec2
    size*: Vec2
    open*: bool = true
    collapsed*: bool
    order*: int
    scroll*: Vec2

  TabsState* = object
    scroll*: Vec2
    selected: Id
    shown: Id
    order: seq[Id]

  WindowEdge = enum
    leftEdge, topEdge, rightEdge, bottomEdge

  MouseCursor* = enum
    arrowCursor, horizontalCursor, verticalCursor, diagonalCursor, antiDiagonalCursor

  WindowFrame* = object
    shown: bool
    expanded: bool
    closed: bool
    frame: Handle
    window: Handle
    scrolls: bool
    scrollBody: ScrollFrame
    plainBody: Handle

  TabsFrame = object
    root: Handle
    strip: int
    scrolls: bool
    scrollBody: ScrollFrame
    plainBody: Handle
    reorderable: bool
    orientation: Orientation
    previous: seq[Id]
    selected: Id
    pending: Id
    shown: Id
    drawn: Id
    dragged: Id
    seen: seq[Id]
    nodes: seq[int]

  Bounds = object
    parent: Id
    position: Vec2
    size: Vec2
    clip: ClipRect
    pieces: seq[CurvePiece]
    reach: float32
    content: Vec2
    scrollable: bool
    floating: bool
    window: bool
    grip: float32

  Ui* = object
    size: Vec2
    scale: float32
    mouse: Mouse
    hoverId: Id
    activeIds: array[MouseButton, Id]
    pressIds: array[MouseButton, Id]
    releaseIds: array[MouseButton, Id]
    previousBounds: Table[Id, Bounds]
    scrollTarget: Id
    grabOffset: float32
    windowGrab: Vec2
    resizeEdges: set[WindowEdge]
    resizeStart: tuple[position, size: Vec2]
    resizePress: Vec2
    mouseCursor: MouseCursor
    frontWindow: Id
    currentFrontWindow: Id
    topOrder: int
    currentTopOrder: int
    tabFrames: seq[TabsFrame]
    currentBounds: Table[Id, Bounds]
    previousOrder: seq[Id]
    currentOrder: seq[Id]
    hoverChain: HashSet[Id]
    pressChains: array[MouseButton, HashSet[Id]]
    indices: Table[Id, int]
    nodes: seq[Node]
    stack: seq[int]
    scopes: seq[Id]
    used: Table[Id, int]
    atlas: Atlas
    theme: Theme
    drawList: DrawList

const
  atlasTexture = 1'u32
  colorTexture = 2'u32
  lineSlop = 4'f32
  scrollStep = 40'f32
  windowGrip = 4'f32
  windowVisible = 40'f32
  windowCornerReach = 12'f32
  windowTitleFallback = 28'f32

proc imageTexture(index: int): uint32 =
  colorTexture + 1 + index.uint32

proc newImpressive*(atlas: Atlas; theme: Theme = nil): Ui =
  for icon in builtinIcons:
    atlas.add(icon)

  Ui(atlas: atlas, theme: theme, mouse: Mouse(position: vec2(-Inf, -Inf)), drawList: DrawList())

proc `theme=`*(ui: var Ui; theme: Theme) =
  ui.theme = theme

proc id*(handle: Handle): Id =
  handle.id

proc hovered*(handle: Handle): bool =
  handle.hovered

proc scroll*(handle: Handle): Vec2 =
  handle.scrollDelta

proc pressed*(handle: Handle; button = MouseButton.left): bool =
  button in handle.pressedButtons

proc held*(handle: Handle; button = MouseButton.left): bool =
  button in handle.heldButtons

proc clicked*(handle: Handle; button = MouseButton.left): bool =
  button in handle.clickedButtons

proc mouseDown*(handle: Handle; button = MouseButton.left): bool =
  button in handle.downButtons

proc mouseUp*(handle: Handle; button = MouseButton.left): bool =
  button in handle.upButtons

proc dismissed*(handle: Handle; button = MouseButton.left): bool =
  button in handle.dismissedButtons

proc changed*(handle: Handle): bool =
  handle.changed

proc checked*(handle: Handle): bool =
  handle.checked

proc closed*(handle: Handle): bool =
  handle.closed

proc mouseCursor*(ui: Ui): MouseCursor =
  ui.mouseCursor

proc callSiteId*(file: string; line, column: int): Id =
  hash((file, line, column))

macro callSite*(node: typed): Id =
  let info = node.lineInfoObj
  newLit(callSiteId(info.filename, info.line, info.column))


proc anchor*(handle: Handle; fraction = vec2(0.5, 0.5); offset = vec2(0, 0)): Anchor =
  Anchor(kind: boxAnchor, target: handle.id, fraction: fraction, offset: offset)


proc left*(handle: Handle; offset = vec2(0, 0)): Anchor =
  handle.anchor(vec2(0, 0.5), offset)


proc right*(handle: Handle; offset = vec2(0, 0)): Anchor =
  handle.anchor(vec2(1, 0.5), offset)


proc top*(handle: Handle; offset = vec2(0, 0)): Anchor =
  handle.anchor(vec2(0.5, 0), offset)


proc bottom*(handle: Handle; offset = vec2(0, 0)): Anchor =
  handle.anchor(vec2(0.5, 1), offset)


proc center*(handle: Handle; offset = vec2(0, 0)): Anchor =
  handle.anchor(vec2(0.5, 0.5), offset)


proc placement*(target: Anchor; pivot: Vec2): Placement =
  Placement(target: target, pivot: pivot)


proc below*(handle: Handle; offset = vec2(0, 0)): Placement =
  placement(handle.anchor(vec2(0, 1), offset), vec2(0, 0))


proc above*(handle: Handle; offset = vec2(0, 0)): Placement =
  placement(handle.anchor(vec2(0, 0), offset), vec2(0, 1))


proc rightOf*(handle: Handle; offset = vec2(0, 0)): Placement =
  placement(handle.anchor(vec2(1, 0), offset), vec2(0, 0))


proc leftOf*(handle: Handle; offset = vec2(0, 0)): Placement =
  placement(handle.anchor(vec2(0, 0), offset), vec2(1, 0))


proc radiiOf(style: ComputedStyle): Vec4 =
  let radius = style.radius
  vec4(radius.topLeft, radius.topRight, radius.bottomRight, radius.bottomLeft)

proc modulate(a, b: Color): Color =
  color(a.r * b.r, a.g * b.g, a.b * b.b, a.a * b.a)

proc orient(image: Image; v: float32): float32 =
  if image.flipped:
    return 1 - v

  v


proc orient(image: Image; vs: array[4, float32]): array[4, float32] =
  for index, v in vs:
    result[index] = image.orient(v)


proc orient(image: Image; uv: Vec2): Vec2 =
  vec2(uv.x, image.orient(uv.y))


proc drawSlices(ui: var Ui; position, size: Vec2; slice: BackgroundImage; tint: Color; radii: Vec4) =
  let index = ui.atlas.imageIndex(slice.image)
  if index < 0:
    return
  let image = ui.atlas.images[index]
  let pixels = vec2(image.width.float32, image.height.float32)
  let slices = slice.slices
  let origin = position * ui.scale
  let extent = size * ui.scale
  let low = vec2(slices.left, slices.top) * ui.scale
  let high = vec2(slices.right, slices.bottom) * ui.scale
  var fit = vec2(1, 1)
  if low.x + high.x > extent.x: fit.x = extent.x / (low.x + high.x)
  if low.y + high.y > extent.y: fit.y = extent.y / (low.y + high.y)
  let first = vec2(round(origin.x), round(origin.y))
  let last = vec2(round(origin.x + extent.x), round(origin.y + extent.y))
  let xs = [first.x, round(origin.x + low.x * fit.x), round(origin.x + extent.x - high.x * fit.x), last.x]
  let ys = [first.y, round(origin.y + low.y * fit.y), round(origin.y + extent.y - high.y * fit.y), last.y]
  let us = [0'f32, clamp(slices.left / pixels.x, 0, 1), clamp(1 - slices.right / pixels.x, 0, 1), 1]
  let vs = image.orient([0'f32, clamp(slices.top / pixels.y, 0, 1), clamp(1 - slices.bottom / pixels.y, 0, 1), 1])
  for row in 0 .. 2:
    for column in 0 .. 2:
      let corner = vec2(xs[column], ys[row])
      let pieceSize = vec2(xs[column + 1], ys[row + 1]) - corner
      if pieceSize.x <= 0 or pieceSize.y <= 0:
        continue
      let uv0 = vec2(us[column], vs[row])
      let uv1 = vec2(us[column + 1], vs[row + 1])
      let local = corner - origin
      let source = (uv1 - uv0) * pixels * ui.scale
      let tiled = slice.fill == tile and (row == 1 or column == 1) and source.x > 0 and source.y > 0
      if tiled:
        let repeats = vec2(
          if column == 1: pieceSize.x / source.x else: 1,
          if row == 1: pieceSize.y / source.y else: 1
        )
        let rect = vec4(uv0.x, uv0.y, uv1.x - uv0.x, uv1.y - uv0.y)
        ui.drawList.addPiece(corner, pieceSize, vec2(0, 0), repeats, tint, radii, imageTexture(index), local, extent, rect)
      else:
        ui.drawList.addPiece(corner, pieceSize, uv0, uv1, tint, radii, imageTexture(index), local, extent)

proc isSliced(slices: Sides): bool =
  slices.top > 0 or slices.right > 0 or slices.bottom > 0 or slices.left > 0


proc containRect(position, size, pixels: Vec2): tuple[position, size: Vec2] =
  let scale = min(size.x / pixels.x, size.y / pixels.y)
  let fitted = pixels * scale
  (position + (size - fitted) * 0.5, fitted)


proc coverUvs(size, pixels: Vec2): tuple[low, high: Vec2] =
  let scale = max(size.x / pixels.x, size.y / pixels.y)
  let visible = size / (pixels * scale)
  let low = (vec2(1, 1) - visible) * 0.5
  (low, low + visible)


proc drawFitted(ui: var Ui; position, size: Vec2; slice: BackgroundImage; fit: Fit; tint: Color; radii: Vec4) =
  let index = ui.atlas.imageIndex(slice.image)

  if index < 0:
    return

  let image = ui.atlas.images[index]
  let pixels = vec2(image.width.float32, image.height.float32)

  if pixels.x <= 0 or pixels.y <= 0 or size.x <= 0 or size.y <= 0:
    return

  if fit == contain:
    let rect = containRect(position, size, pixels)
    ui.drawList.addQuad(rect.position * ui.scale, rect.size * ui.scale, image.orient(vec2(0, 0)), image.orient(vec2(1, 1)), tint, radii, imageTexture(index))
    return

  let uvs = coverUvs(size, pixels)
  ui.drawList.addQuad(position * ui.scale, size * ui.scale, image.orient(uvs.low), image.orient(uvs.high), tint, radii, imageTexture(index))


proc drawImage(ui: var Ui; position, size: Vec2; style: ComputedStyle; radii: Vec4) =
  let tint = style.backgroundImage.tint.modulate(style.tint)

  if tint.a <= 0:
    return

  if style.fit == fill or style.backgroundImage.slices.isSliced:
    ui.drawSlices(position, size, style.backgroundImage, tint, radii)
    return

  ui.drawFitted(position, size, style.backgroundImage, style.fit, tint, radii)


proc drawBox(ui: var Ui; position, size: Vec2; style: ComputedStyle) =
  let white = ui.atlas.whiteUv
  let radii = style.radiiOf
  if style.background.a > 0:
    ui.drawList.addQuad(position * ui.scale, size * ui.scale, white, white, style.background, radii * ui.scale, atlasTexture)
  ui.drawImage(position, size, style, radii * ui.scale)
  if style.border > 0 and style.borderColor.a > 0:
    ui.drawList.addQuad(position * ui.scale, size * ui.scale, white, white, style.borderColor, radii * ui.scale, atlasTexture, style.border * ui.scale)

proc shape(ui: Ui; text: string; style: ComputedStyle): TextShape =
  if text.len > 0 and ui.atlas.hasFonts:
    result = ui.atlas.shape(style.font, text, style.fontSize, style.language)

proc drawGlyph(ui: var Ui; pen: Vec2; glyph: Glyph; style: ComputedStyle) =
  if glyph.size.x <= 0 or glyph.size.y <= 0:
    return

  var origin = pen + glyph.offset

  if glyph.exact:
    origin = vec2(round(origin.x), round(origin.y))

  let texture = if glyph.color: colorTexture else: atlasTexture
  let tint = if glyph.color: color(1, 1, 1, style.textColor.a) else: style.textColor
  ui.drawList.addQuad(origin, glyph.size, glyph.uv0, glyph.uv1, tint, vec4(0, 0, 0, 0), texture)


proc drawRun(ui: var Ui; pen: var Vec2; text: string; style: ComputedStyle; pixelSize: float32) =
  var previous = Rune(0)
  var index = 0

  while index < text.len:
    let unit = ui.atlas.unitAt(style.font, text, index, style.fontSize, style.language)

    if previous.int32 != 0 and not unit.joined:
      pen.x += ui.atlas.kerning(style.font, previous, unit.rune, pixelSize, style.language)

    ui.drawGlyph(pen, unit.glyph, style)
    pen.x += unit.glyph.advance
    previous = if unit.joined: Rune(0) else: unit.rune
    index = unit.stop

proc drawText(ui: var Ui; position: Vec2; node: Node) =
  if not ui.atlas.hasFonts:
    return
  let style = node.style
  let pixelSize = style.fontSize * ui.scale
  for line in node.lines:
    var pen = vec2(position.x * ui.scale, (position.y + line.top + line.ascent) * ui.scale)
    let first = node.shape.offsets[line.first]
    let last = node.shape.offsets[line.last]
    ui.drawRun(pen, node.text[first ..< last], style, pixelSize)
    if line.ellipsis:
      ui.drawRun(pen, node.shape.ellipsis, style, pixelSize)

proc contains(position, size, point: Vec2): bool =
  point.x >= position.x and point.y >= position.y and
    point.x < position.x + size.x and point.y < position.y + size.y

proc contains(bounds: Bounds; point: Vec2): bool =
  if not contains(bounds.clip.position, bounds.clip.size, point):
    return false

  if bounds.pieces.len > 0:
    return bounds.pieces.distance(point) <= bounds.reach

  contains(bounds.position, bounds.size, point)

proc scaled(clip: ClipRect; scale: float32): ClipRect =
  ClipRect(position: clip.position * scale, size: clip.size * scale)

proc paddingBox(node: Node): ClipRect =
  let border = vec2(node.style.border, node.style.border)
  ClipRect(position: node.position + border, size: max(node.size - border * 2, vec2(0, 0)))

proc scopedId(ui: var Ui; site: Id): Id =
  result = hash((ui.scopes[^1], site))
  let occurrence = ui.used.getOrDefault(result, 0)
  ui.used[result] = occurrence + 1
  if occurrence > 0:
    result = hash((result, occurrence))

proc pushScope*(ui: var Ui; key: Hash) =
  ui.scopes.add hash((ui.scopes[^1], key))

proc popScope*(ui: var Ui) =
  if ui.scopes.len > 1:
    ui.scopes.setLen(ui.scopes.len - 1)

proc interact(ui: var Ui; id: Id; disabled: bool): Handle =
  result.id = id

  if disabled:
    return

  result.hovered = id in ui.hoverChain

  if ui.hoverId == id:
    result.scrollDelta = ui.mouse.scroll

  for button, state in ui.mouse.buttons:
    let held = ui.activeIds[button] == id and state.down
    let released = state.released and ui.releaseIds[button] == id

    if held:
      result.heldButtons.incl button

    if held and result.hovered:
      result.pressedButtons.incl button

    if state.pressed and ui.pressIds[button] == id:
      result.downButtons.incl button

    if released:
      result.upButtons.incl button

    if released and ui.activeIds[button] == id:
      result.clickedButtons.incl button


proc stateStyle(ui: var Ui; handle: var Handle; class, parentClasses: openArray[Class]; style: openArray[Property]; inherited: bool; parentStates: set[PropertyKind]): ComputedStyle =
  result = compute(ui.theme, class, parentClasses, style, handle.hovered, handle.held(left), inherited, parentStates, handle.checked, handle.front)

  if inherited:
    result.disabled = true
    return

  if not result.disabled:
    return

  handle = Handle(id: handle.id, checked: handle.checked, front: handle.front)
  result = compute(ui.theme, class, parentClasses, style, disabled = true, parentStates = parentStates, checked = handle.checked, front = handle.front)


proc computeStyle(ui: var Ui; handle: var Handle; class, parentClasses: openArray[Class]; style: openArray[Property]; parentStates: set[PropertyKind]): ComputedStyle =
  let parent = ui.nodes[ui.stack[^1]].style
  result = ui.stateStyle(handle, class, parentClasses, style, parent.disabled, parentStates)

  if result.language.len == 0:
    result.language = parent.language


proc statesOf(handle: Handle; style: ComputedStyle): set[PropertyKind] =
  if handle.hovered:
    result.incl PropertyKind.hover

  if handle.held(left):
    result.incl PropertyKind.active

  if style.disabled:
    result.incl PropertyKind.disabled

  if handle.checked:
    result.incl PropertyKind.checked

  if handle.front:
    result.incl PropertyKind.front


proc openBox(ui: var Ui; id: Id; text: string; class: openArray[Class]; style: openArray[Property]; checked: bool; front = false): Handle =
  let parent = ui.stack[^1]
  result = ui.interact(id, ui.nodes[parent].style.disabled)
  result.checked = checked
  result.front = front
  let computed = ui.computeStyle(result, class, ui.nodes[parent].classes, style, ui.nodes[parent].states)
  var node = newNode(id, parent, text, class, ui.shape(text, computed), computed)
  node.states = result.statesOf(computed)
  result.node = ui.nodes.append node
  ui.stack.add result.node
  ui.scopes.add id


proc boxAt*(ui: var Ui; site: Id; text: string; class: openArray[Class]; style: openArray[Property]; checked = false): Handle {.discardable.} =
  ui.openBox(ui.scopedId(site), text, class, style, checked)


proc peekAt(ui: var Ui; id: Id; class: openArray[Class]; style: openArray[Property]; checked: bool): Handle =
  let parent = ui.stack[^1]
  result = ui.interact(id, ui.nodes[parent].style.disabled)
  result.checked = checked
  discard ui.computeStyle(result, class, ui.nodes[parent].classes, style, ui.nodes[parent].states)


proc clickedAt(ui: var Ui; id: Id; class: openArray[Class]; style: openArray[Property]; checked: bool): bool =
  ui.peekAt(id, class, style, checked).clicked

proc closeBox*(ui: var Ui; handle: Handle): Handle {.discardable.} =
  if ui.stack.len > 1:
    ui.stack.setLen(ui.stack.len - 1)
  ui.popScope()
  handle

template box*(ui: var Ui; text: string; class: openArray[Class]; style: openArray[Property]; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let handle = ui.boxAt(id, text, class, style)
  body
  ui.closeBox(handle)

template box*(ui: var Ui; body: untyped): Handle =
  ui.box("", [], [], body)

template box*(ui: var Ui; text: string; body: untyped): Handle =
  ui.box(text, [], [], body)

template box*(ui: var Ui; class: openArray[Class]; body: untyped): Handle =
  ui.box("", class, [], body)

template box*(ui: var Ui; style: openArray[Property]; body: untyped): Handle =
  ui.box("", [], style, body)

template box*(ui: var Ui; text: string; class: openArray[Class]; body: untyped): Handle =
  ui.box(text, class, [], body)

template box*(ui: var Ui; text: string; style: openArray[Property]; body: untyped): Handle =
  ui.box(text, [], style, body)

template box*(ui: var Ui; class: openArray[Class]; style: openArray[Property]; body: untyped): Handle =
  ui.box("", class, style, body)

template keyed*(ui: var Ui; key: typed; body: untyped) =
  ui.pushScope(hash(key))
  body
  ui.popScope()

proc lineAt*(ui: var Ui; site: Id; knots: openArray[Knot]; class: openArray[Class]; style: openArray[Property]; checked = false): Handle {.discardable.} =
  let id = ui.scopedId(site)
  let parent = ui.stack[^1]
  result = ui.interact(id, ui.nodes[parent].style.disabled)
  result.checked = checked
  let computed = ui.computeStyle(result, class, ui.nodes[parent].classes, style, ui.nodes[parent].states)
  var node = newNode(id, parent, "", class, TextShape(), computed)
  node.states = result.statesOf(computed)
  node.kind = lineNode
  node.knots = @knots
  result.node = ui.nodes.append node


proc anchorId(ui: Ui; anchor: Anchor; parent: int): Id =
  if anchor.kind == parentAnchor:
    return ui.nodes[parent].id

  anchor.target


proc openFloating(ui: var Ui; handle: Handle; class: openArray[Class]; computed: ComputedStyle): int =
  var node = newNode(handle.id, ui.stack[^1], "", class, TextShape(), computed)
  node.states = handle.statesOf(computed)
  node.kind = overlayNode
  result = ui.nodes.append node
  ui.stack.add result
  ui.scopes.add handle.id


proc overlayAt*(ui: var Ui; site: Id; placement: Placement; class: openArray[Class]; style: openArray[Property]): Handle {.discardable.} =
  let id = ui.scopedId(site)
  let parent = ui.stack[^1]
  result = ui.interact(id, ui.nodes[parent].style.disabled)
  let computed = ui.computeStyle(result, class, [], style, {})
  let anchor = ui.anchorId(placement.target, parent)

  for button, state in ui.mouse.buttons:
    let outside = id notin ui.pressChains[button] and anchor notin ui.pressChains[button]

    if state.pressed and outside and not computed.disabled:
      result.dismissedButtons.incl button

  result.node = ui.openFloating(result, class, computed)
  ui.nodes[result.node].placement = placement


template overlay*(ui: var Ui; placement: Placement; class: openArray[Class]; style: openArray[Property]; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let handle = ui.overlayAt(id, placement, class, style)
  body
  ui.closeBox(handle)


template overlay*(ui: var Ui; placement: Placement; body: untyped): Handle =
  ui.overlay(placement, [], [], body)


template overlay*(ui: var Ui; placement: Placement; class: openArray[Class]; body: untyped): Handle =
  ui.overlay(placement, class, [], body)


template overlay*(ui: var Ui; placement: Placement; style: openArray[Property]; body: untyped): Handle =
  ui.overlay(placement, [], style, body)


template line*(ui: var Ui; knots: openArray[Knot]; class: openArray[Class]; style: openArray[Property]): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.lineAt(id, knots, class, style)


template line*(ui: var Ui; knots: openArray[Knot]): Handle =
  ui.line(knots, [], [])


template line*(ui: var Ui; knots: openArray[Knot]; class: openArray[Class]): Handle =
  ui.line(knots, class, [])


template line*(ui: var Ui; knots: openArray[Knot]; style: openArray[Property]): Handle =
  ui.line(knots, [], style)


proc withClass(class: Class; classes: openArray[Class]): seq[Class] =
  result = @[class]
  result.add classes

template text*(ui: var Ui; content: string; class: openArray[Class]; style: openArray[Property]): Handle =
  ui.box(content, withClass(textClass, class), style):
    discard

template text*(ui: var Ui; content: string): Handle =
  ui.text(content, [], [])

template text*(ui: var Ui; content: string; class: openArray[Class]): Handle =
  ui.text(content, class, [])

template text*(ui: var Ui; content: string; style: openArray[Property]): Handle =
  ui.text(content, [], style)

template button*(ui: var Ui; label: string; class: openArray[Class]; style: openArray[Property]): Handle =
  ui.box(label, withClass(buttonClass, class), style):
    discard

template button*(ui: var Ui; label: string): Handle =
  ui.button(label, [], [])

template button*(ui: var Ui; label: string; class: openArray[Class]): Handle =
  ui.button(label, class, [])

template button*(ui: var Ui; label: string; style: openArray[Property]): Handle =
  ui.button(label, [], style)

proc naturalSize(style: ComputedStyle; image: Image): Vec2 =
  let pixels = vec2(image.width.float32, image.height.float32)

  if style.width > 0 and style.height > 0:
    return vec2(style.width, style.height)

  if pixels.x <= 0 or pixels.y <= 0:
    return pixels

  if style.width > 0:
    return vec2(style.width, style.width * pixels.y / pixels.x)

  if style.height > 0:
    return vec2(style.height * pixels.x / pixels.y, style.height)

  pixels


proc fitImage(ui: var Ui; node: int; image: Image) =
  let size = ui.nodes[node].style.naturalSize(image)
  ui.nodes[node].style.width = size.x
  ui.nodes[node].style.height = size.y


proc imageAt*(ui: var Ui; site: Id; image: Image; class: openArray[Class]; style: openArray[Property]): Handle {.discardable.} =
  result = ui.boxAt(site, "", class, @[backgroundImage(image, slices(0))] & @style)
  ui.fitImage(result.node, image)
  ui.closeBox(result)


template image*(ui: var Ui; source: Image; class: openArray[Class]; style: openArray[Property]): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.imageAt(id, source, withClass(imageClass, class), style)


template image*(ui: var Ui; source: Image): Handle =
  ui.image(source, [], [])


template image*(ui: var Ui; source: Image; class: openArray[Class]): Handle =
  ui.image(source, class, [])


template image*(ui: var Ui; source: Image; style: openArray[Property]): Handle =
  ui.image(source, [], style)


proc iconAt(ui: var Ui; image: Image) =
  ui.imageAt(hash("icon"), image, [widgetIconClass], [])


template iconButton*(ui: var Ui; image: Image; class: openArray[Class]; style: openArray[Property]): Handle =
  ui.box(withClass(iconButtonClass, class), style):
    ui.iconAt(image)


template iconButton*(ui: var Ui; image: Image): Handle =
  ui.iconButton(image, [], [])


template iconButton*(ui: var Ui; image: Image; class: openArray[Class]): Handle =
  ui.iconButton(image, class, [])


template iconButton*(ui: var Ui; image: Image; style: openArray[Property]): Handle =
  ui.iconButton(image, [], style)


proc fraction(value, min, max: float32): float32 =
  if max <= min:
    return 0

  clamp((value - min) / (max - min), 0, 1)


proc snap(value, min, max, step: float32): float32 =
  if step <= 0:
    return value

  clamp(min + round((value - min) / step) * step, min, max)


proc dragFraction(ui: Ui; id: Id; orientation: Orientation): float32 =
  let bounds = ui.previousBounds.getOrDefault(id)
  let knob = ui.previousBounds.getOrDefault(hash((id, hash("knob"))))
  let axis = if orientation == horizontal: 0 else: 1
  let span = bounds.size[axis] - knob.size[axis]

  if span <= 0:
    return 0

  let offset = clamp((ui.mouse.position[axis] - bounds.position[axis] - ui.grabOffset) / span, 0, 1)

  if orientation == vertical:
    return 1 - offset

  offset


proc grabbed(ui: Ui; id: Id; orientation: Orientation): float32 =
  let knob = ui.previousBounds.getOrDefault(hash((id, hash("knob"))))
  let axis = if orientation == horizontal: 0 else: 1
  let offset = ui.mouse.position[axis] - knob.position[axis]

  if offset < 0 or offset > knob.size[axis]:
    return knob.size[axis] / 2

  offset


proc grab(ui: var Ui; handle: Handle; orientation: Orientation) =
  if handle.mouseDown:
    ui.grabOffset = ui.grabbed(handle.id, orientation)


proc mainSize(orientation: Orientation; length: float32): Property =
  if orientation == horizontal:
    return width(length)

  height(length)


proc part(ui: var Ui; site: string; class: Class; properties: openArray[Property]) =
  let part = ui.boxAt(hash(site), "", [class], properties)
  ui.closeBox(part)


proc sliderParts(ui: var Ui; amount: float32; orientation: Orientation) =
  let fill = [mainSize(orientation, 0), grow(amount)]
  let rest = [mainSize(orientation, 0), grow(1 - amount)]

  if orientation == horizontal:
    ui.part("fill", widgetFillClass, fill)
    ui.part("knob", widgetKnobClass, [])
    ui.part("rest", widgetRestClass, rest)
    return

  ui.part("rest", widgetRestClass, rest)
  ui.part("knob", widgetKnobClass, [])
  ui.part("fill", widgetFillClass, fill)


proc orientedClasses(root: Class; orientation: Orientation; class: openArray[Class]): seq[Class] =
  result = withClass(root, class)

  if orientation == vertical:
    result.add widgetVerticalClass


proc orientedDirection(orientation: Orientation): Property =
  if orientation == horizontal:
    return direction(Direction.row)

  direction(Direction.column)


proc sliderAt*(ui: var Ui; site: Id; value: var float32; min, max, step: float32; orientation: Orientation; class: openArray[Class]; style: openArray[Property]): Handle {.discardable.} =
  result = ui.boxAt(site, "", sliderClass.orientedClasses(orientation, class), @[orientedDirection(orientation)] & @style)
  ui.grab(result, orientation)

  if result.held:
    let dragged = snap(min + ui.dragFraction(result.id, orientation) * (max - min), min, max, step)
    result.changed = dragged != value
    value = dragged

  ui.sliderParts(fraction(value, min, max), orientation)
  ui.closeBox(result)


template slider*(ui: var Ui; value: var float32; min, max: float32; step = 0'f32; orientation = horizontal; class: openArray[Class] = []; style: openArray[Property] = []): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.sliderAt(id, value, min, max, step, orientation, class, style)


proc progressParts(ui: var Ui; amount: float32; orientation: Orientation) =
  let fill = [mainSize(orientation, 0), grow(amount)]
  let rest = [mainSize(orientation, 0), grow(1 - amount)]

  if orientation == horizontal:
    ui.part("fill", widgetFillClass, fill)
    ui.part("rest", widgetRestClass, rest)
    return

  ui.part("rest", widgetRestClass, rest)
  ui.part("fill", widgetFillClass, fill)


proc progressLabel(ui: var Ui; label: string) =
  if label.len == 0:
    return

  let part = ui.boxAt(hash("label"), label, [widgetLabelClass], [])
  ui.closeBox(part)


proc openProgress(ui: var Ui; site: Id; orientation: Orientation; class: openArray[Class]; style: openArray[Property]): Handle =
  ui.boxAt(site, "", progressClass.orientedClasses(orientation, class), @[orientedDirection(orientation)] & @style)


proc closeProgress(ui: var Ui; handle: Handle; amount: float32; label: string; orientation: Orientation) =
  ui.progressParts(amount, orientation)
  ui.progressLabel(label)
  ui.closeBox(handle)


proc progressAt*(ui: var Ui; site: Id; value, min, max: float32; label: string; orientation: Orientation; class: openArray[Class]; style: openArray[Property]): Handle {.discardable.} =
  result = ui.openProgress(site, orientation, class, style)
  ui.closeProgress(result, fraction(value, min, max), label, orientation)


proc progressAt*(ui: var Ui; site: Id; value: var float32; min, max: float32; interactive: bool; label: string; orientation: Orientation; class: openArray[Class]; style: openArray[Property]): Handle {.discardable.} =
  result = ui.openProgress(site, orientation, class, style)
  ui.grab(result, orientation)

  if interactive and result.held:
    let dragged = min + ui.dragFraction(result.id, orientation) * (max - min)
    result.changed = dragged != value
    value = dragged

  ui.closeProgress(result, fraction(value, min, max), label, orientation)


template progress*(ui: var Ui; value, min, max: float32; label = ""; orientation = horizontal; class: openArray[Class] = []; style: openArray[Property] = []): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.progressAt(id, value, min, max, label, orientation, class, style)


template progress*(ui: var Ui; value: var float32; min, max: float32; interactive: bool; label = ""; orientation = horizontal; class: openArray[Class] = []; style: openArray[Property] = []): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.progressAt(id, value, min, max, interactive, label, orientation, class, style)


proc checkMark(ui: var Ui; checked: bool) =
  if not checked:
    return

  let mark = ui.boxAt(hash("mark"), "", [widgetMarkClass, widgetCheckClass], [], checked)
  ui.closeBox(mark)


proc toggleLabel(ui: var Ui; label: string; checked: bool) =
  if label.len == 0:
    return

  let part = ui.boxAt(hash("label"), label, [widgetLabelClass], [], checked)
  ui.closeBox(part)


proc checkboxAt*(ui: var Ui; site: Id; value: var bool; label: string; class: openArray[Class]; style: openArray[Property]): Handle {.discardable.} =
  let id = ui.scopedId(site)
  let classes = withClass(checkboxClass, class)
  let clicked = ui.clickedAt(id, classes, style, value)

  if clicked:
    value = not value

  result = ui.openBox(id, "", classes, style, value)
  result.changed = clicked

  let box = ui.boxAt(hash("box"), "", [widgetBoxClass], [], value)
  ui.checkMark(value)
  ui.closeBox(box)
  ui.toggleLabel(label, value)
  ui.closeBox(result)


template checkbox*(ui: var Ui; value: var bool; label = ""; class: openArray[Class] = []; style: openArray[Property] = []): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.checkboxAt(id, value, label, class, style)


proc radioDot(ui: var Ui; checked: bool) =
  if not checked:
    return

  let dot = ui.boxAt(hash("mark"), "", [widgetMarkClass, widgetDotClass], [], checked)
  ui.closeBox(dot)


proc radioAt*[T](ui: var Ui; site: Id; selected: var T; option: T; label: string; class: openArray[Class]; style: openArray[Property]): Handle {.discardable.} =
  let id = ui.scopedId(site)
  let classes = withClass(radioClass, class)
  let clicked = ui.clickedAt(id, classes, style, selected == option) and selected != option

  if clicked:
    selected = option

  result = ui.openBox(id, "", classes, style, selected == option)
  result.changed = clicked

  let checked = selected == option
  let box = ui.boxAt(hash("box"), "", [widgetBoxClass], [], checked)
  ui.radioDot(checked)
  ui.closeBox(box)
  ui.toggleLabel(label, checked)
  ui.closeBox(result)


template radio*[T](ui: var Ui; selected: var T; option: T; label = ""; class: openArray[Class] = []; style: openArray[Property] = []): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.radioAt(id, selected, option, label, class, style)


proc scrollParts(ui: var Ui; offset, content, viewport: float32; orientation: Orientation) =
  var before = 0'f32
  var thumb = 1'f32
  var after = 0'f32

  if content > viewport:
    before = offset / content
    thumb = viewport / content
    after = max(1 - before - thumb, 0)

  ui.part("before", widgetRestClass, [mainSize(orientation, 0), grow(before)])
  ui.part("knob", widgetThumbClass, [mainSize(orientation, 0), grow(thumb)])
  ui.part("after", widgetRestClass, [mainSize(orientation, 0), grow(after)])


proc thumbFraction(ui: Ui; id: Id; orientation: Orientation): float32 =
  let fraction = ui.dragFraction(id, orientation)

  if orientation == vertical:
    return 1 - fraction

  fraction


proc scrollbarAt*(ui: var Ui; site: Id; offset: var float32; content, viewport: float32; orientation: Orientation; class: openArray[Class]; style: openArray[Property]): Handle {.discardable.} =
  result = ui.boxAt(site, "", scrollbarClass.orientedClasses(orientation, class), @[orientedDirection(orientation)] & @style)
  let range = max(content - viewport, 0)
  var moved = clamp(offset, 0, range)
  ui.grab(result, orientation)

  if result.held and range > 0:
    moved = ui.thumbFraction(result.id, orientation) * range

  result.changed = moved != offset
  offset = moved
  ui.scrollParts(offset, content, viewport, orientation)
  ui.closeBox(result)


template scrollbar*(ui: var Ui; offset: var float32; content, viewport: float32; orientation = vertical; class: openArray[Class] = []; style: openArray[Property] = []): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.scrollbarAt(id, offset, content, viewport, orientation, class, style)


proc visible(visibility: ScrollbarVisibility; overflowing: bool): bool =
  case visibility
  of automatic: overflowing
  of always: true
  of never: false


proc wheel(ui: Ui; root: Handle; viewport: Id): Vec2 =
  if ui.nodes[root.node].style.disabled or ui.scrollTarget != viewport:
    return vec2(0, 0)

  ui.mouse.scroll * scrollStep


proc clampOffset(offset, content, view: Vec2): Vec2 =
  vec2(clamp(offset.x, 0, max(content.x - view.x, 0)), clamp(offset.y, 0, max(content.y - view.y, 0)))


proc openScrollBox*(ui: var Ui; site: Id; offset: var Vec2; class: openArray[Class]; style: openArray[Property]; horizontalBar, verticalBar: ScrollbarVisibility): ScrollFrame =
  result.root = ui.boxAt(site, "", withClass(scrollBoxClass, class), style)
  let viewport = hash((hash((result.root.id, hash("body"))), hash("viewport")))
  let previous = ui.previousBounds.getOrDefault(viewport)
  result.content = previous.content
  result.view = previous.size
  result.offset = offset
  offset = clampOffset(offset - ui.wheel(result.root, viewport), result.content, result.view)
  result.horizontalBar = horizontalBar.visible(result.content.x > result.view.x)
  result.verticalBar = verticalBar.visible(result.content.y > result.view.y)
  result.body = ui.boxAt(hash("body"), "", [widgetBodyClass], [])
  result.viewport = ui.boxAt(hash("viewport"), "", [widgetViewportClass], [])
  ui.nodes[result.viewport.node].scrollable = true


proc barWidth(ui: Ui; bar: Handle): float32 =
  let width = ui.nodes[bar.node].style.width

  if width > 0:
    return width

  ui.previousBounds.getOrDefault(bar.id).size.x


proc scrollCorner(ui: var Ui; bar: Handle) =
  if bar.node == 0:
    return

  let corner = ui.boxAt(hash("corner"), "", [widgetCornerClass], [width(ui.barWidth(bar))])
  ui.closeBox(corner)


proc bottomBar(ui: var Ui; frame: ScrollFrame; offset: var float32; bar: Handle) =
  let spacing = ui.nodes[frame.body.node].style.gap
  let row = ui.boxAt(hash("bottom"), "", [], [direction(Direction.row), gap(spacing)])
  ui.scrollbarAt(hash("horizontal"), offset, frame.content.x, frame.view.x, horizontal, [], [grow(1)])
  ui.scrollCorner(bar)
  ui.closeBox(row)


proc closeScrollBox*(ui: var Ui; frame: ScrollFrame; offset: var Vec2): Handle {.discardable.} =
  var moved = clampOffset(offset, frame.content, frame.view)
  var bar: Handle
  ui.closeBox(frame.viewport)

  if frame.verticalBar:
    bar = ui.scrollbarAt(hash("vertical"), moved.y, frame.content.y, frame.view.y, vertical, [], [])

  ui.closeBox(frame.body)

  if frame.horizontalBar:
    ui.bottomBar(frame, moved.x, bar)

  ui.nodes[frame.viewport.node].scroll = moved
  offset = moved
  result = ui.closeBox(frame.root)
  result.changed = moved != frame.offset


template scrollBox*(ui: var Ui; offset: var Vec2; class: openArray[Class]; style: openArray[Property]; horizontalBar, verticalBar: ScrollbarVisibility; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let frame = ui.openScrollBox(id, offset, class, style, horizontalBar, verticalBar)
  body
  ui.closeScrollBox(frame, offset)


template scrollBox*(ui: var Ui; offset: var Vec2; body: untyped): Handle =
  ui.scrollBox(offset, [], [], automatic, automatic, body)


template scrollBox*(ui: var Ui; offset: var Vec2; class: openArray[Class]; body: untyped): Handle =
  ui.scrollBox(offset, class, [], automatic, automatic, body)


template scrollBox*(ui: var Ui; offset: var Vec2; class: openArray[Class]; style: openArray[Property]; body: untyped): Handle =
  ui.scrollBox(offset, class, style, automatic, automatic, body)


proc windowBoxId(frame: Id): Id =
  hash((frame, hash("window")))


proc windowTitleId(frame: Id): Id =
  hash((windowBoxId(frame), hash("title")))


proc adoptMeasured(ui: Ui; state: var WindowState; frame: Id) =
  if state.size != vec2(0, 0):
    return

  let id = windowBoxId(frame)

  if id notin ui.previousBounds:
    return

  let bounds = ui.previousBounds[id]
  state.position = bounds.position
  state.size = bounds.size


proc pressedInside(ui: Ui; id: Id): bool =
  for button, state in ui.mouse.buttons:
    if state.pressed and id in ui.pressChains[button]:
      return true


proc bringToFront(ui: Ui; state: var WindowState; frame: Id) =
  if frame == ui.frontWindow or not ui.pressedInside(frame):
    return

  state.order = ui.topOrder + 1


proc openWindowFrame(ui: var Ui; id: Id; state: WindowState): Handle =
  let parent = ui.stack[^1]
  result = ui.interact(id, ui.nodes[parent].style.disabled)
  let computed = ui.computeStyle(result, [windowFrameClass], [], [padding(windowGrip)], {})
  result.node = ui.openFloating(result, [windowFrameClass], computed)
  ui.nodes[result.node].window = true
  ui.nodes[result.node].order = state.order


proc sizeProperties(state: WindowState): seq[Property] =
  if state.size == vec2(0, 0):
    return

  result.add width(state.size.x)

  if state.collapsed:
    result.add minHeight(0)
    return

  result.add height(state.size.y)


proc sideEdges(point, low, high: Vec2): set[WindowEdge] =
  if point.x < low.x + windowGrip:
    result.incl leftEdge

  if point.x >= high.x - windowGrip:
    result.incl rightEdge

  if point.y < low.y + windowGrip:
    result.incl topEdge

  if point.y >= high.y - windowGrip:
    result.incl bottomEdge


proc horizontalCorners(point, low, high: Vec2): set[WindowEdge] =
  if point.x < low.x + windowCornerReach:
    result.incl leftEdge

  if point.x >= high.x - windowCornerReach:
    result.incl rightEdge


proc verticalCorners(point, low, high: Vec2): set[WindowEdge] =
  if point.y < low.y + windowCornerReach:
    result.incl topEdge

  if point.y >= high.y - windowCornerReach:
    result.incl bottomEdge


proc edgesAt(point: Vec2; bounds: Bounds): set[WindowEdge] =
  let low = bounds.position
  let high = bounds.position + bounds.size
  result = sideEdges(point, low, high)

  if result * {leftEdge, rightEdge} != {}:
    result = result + verticalCorners(point, low, high)

  if result * {topEdge, bottomEdge} != {}:
    result = result + horizontalCorners(point, low, high)


proc beginResize(ui: var Ui; state: WindowState; frame: Handle) =
  if not frame.mouseDown:
    return

  let bounds = ui.previousBounds.getOrDefault(windowBoxId(frame.id))
  ui.resizeEdges = ui.mouse.position.edgesAt(bounds)
  ui.resizeStart = (state.position, state.size)
  ui.resizePress = ui.mouse.position


proc resizeSpan(start, length, delta, minimum, maximum: float32; lowEdge, highEdge: bool): tuple[start, length: float32] =
  var low = start
  var high = start + length

  if lowEdge:
    low += delta

  if highEdge:
    high += delta

  let size = (high - low).bounded(minimum, maximum)

  if lowEdge:
    return (high - size, size)

  (low, size)


proc resize(ui: Ui; state: var WindowState; style: ComputedStyle) =
  let delta = ui.mouse.position - ui.resizePress
  let edges = ui.resizeEdges
  let start = ui.resizeStart
  let horizontal = resizeSpan(start.position.x, start.size.x, delta.x, style.minWidth, style.maxWidth, leftEdge in edges, rightEdge in edges)
  let vertical = resizeSpan(start.position.y, start.size.y, delta.y, style.minHeight, style.maxHeight, topEdge in edges, bottomEdge in edges)
  state.position = vec2(horizontal.start, vertical.start)
  state.size = vec2(horizontal.length, vertical.length)


proc sizable(state: WindowState; style: ComputedStyle): bool =
  style.resizable and not state.collapsed and state.size != vec2(0, 0)


proc resizing(frame: Handle; state: WindowState; style: ComputedStyle): bool =
  frame.held and state.sizable(style)


proc cursorFor(edges: set[WindowEdge]): MouseCursor =
  if edges == {leftEdge, topEdge} or edges == {rightEdge, bottomEdge}:
    return diagonalCursor

  if edges == {rightEdge, topEdge} or edges == {leftEdge, bottomEdge}:
    return antiDiagonalCursor

  if edges * {leftEdge, rightEdge} != {}:
    return horizontalCursor

  if edges * {topEdge, bottomEdge} != {}:
    return verticalCursor

  arrowCursor


proc hoveredEdges(ui: Ui; frame: Handle): set[WindowEdge] =
  if frame.held:
    return ui.resizeEdges

  if ui.hoverId != frame.id or ui.mouse.buttons[MouseButton.left].down:
    return

  ui.mouse.position.edgesAt(ui.previousBounds.getOrDefault(windowBoxId(frame.id)))


proc showResizeCursor(ui: var Ui; frame: Handle; state: WindowState; style: ComputedStyle) =
  if not state.sizable(style):
    return

  let cursor = cursorFor(ui.hoveredEdges(frame))

  if cursor != arrowCursor:
    ui.mouseCursor = cursor


proc applySize(ui: var Ui; window: Handle; state: var WindowState) =
  if state.size == vec2(0, 0):
    return

  let style = ui.nodes[window.node].style
  state.size.x = state.size.x.bounded(style.minWidth, style.maxWidth)
  ui.nodes[window.node].style.width = state.size.x

  if state.collapsed:
    return

  state.size.y = state.size.y.bounded(style.minHeight, style.maxHeight)
  ui.nodes[window.node].style.height = state.size.y


proc fitScreen(ui: var Ui; window: Handle) =
  let room = max(ui.size - vec2(windowVisible, windowVisible) * 2, vec2(0, 0))
  let style = ui.nodes[window.node].style
  let maximumWidth = if style.maxWidth > 0: min(style.maxWidth, room.x) else: room.x
  let maximumHeight = if style.maxHeight > 0: min(style.maxHeight, room.y) else: room.y
  ui.nodes[window.node].style.maxWidth = maximumWidth
  ui.nodes[window.node].style.maxHeight = maximumHeight


proc drag(ui: var Ui; state: var WindowState; title: Handle) =
  if title.mouseDown:
    ui.windowGrab = ui.mouse.position - state.position

  if title.held:
    state.position = ui.mouse.position - ui.windowGrab


proc keepOnScreen(ui: Ui; state: var WindowState; frame: Id) =
  if state.size == vec2(0, 0):
    return

  let measured = ui.previousBounds.getOrDefault(windowTitleId(frame)).size.y
  let titleHeight = if measured > 0: measured else: windowTitleFallback
  state.position.x = clamp(state.position.x, windowVisible - state.size.x, max(ui.size.x - windowVisible, 0))
  state.position.y = clamp(state.position.y, 0, max(ui.size.y - titleHeight, 0))


proc windowButton(ui: var Ui; site: string; class: Class; checked = false): bool =
  let id = ui.scopedId(hash(site))
  let classes = [windowButtonClass, class]
  result = ui.clickedAt(id, classes, [], checked)
  let button = ui.openBox(id, "", classes, [], checked)
  ui.part("mark", widgetMarkClass, [])
  ui.closeBox(button)


proc titleBar(ui: var Ui; state: var WindowState; title: string): tuple[bar: Handle, closed: bool] =
  result.bar = ui.boxAt(hash("title"), "", [windowTitleClass], [])

  if ui.windowButton("collapse", windowCollapseClass, state.collapsed):
    state.collapsed = not state.collapsed

  let caption = ui.boxAt(hash("caption"), title, [textClass, windowCaptionClass], [])
  ui.closeBox(caption)
  result.closed = ui.windowButton("close", windowCloseClass)
  discard ui.closeBox(result.bar)


proc pin(ui: var Ui; frame: Handle; state: WindowState; style: ComputedStyle) =
  let grip = if style.resizable: windowGrip else: 0'f32
  ui.nodes[frame.node].origin = state.position - vec2(grip, grip)
  ui.nodes[frame.node].centered = state.size == vec2(0, 0)
  ui.nodes[frame.node].style.padding = Sides(top: grip, right: grip, bottom: grip, left: grip)

  if state.sizable(style):
    ui.nodes[frame.node].grip = grip * 2


proc openWindowBody(ui: var Ui; frame: var WindowFrame; state: var WindowState) =
  frame.scrolls = ui.nodes[frame.window.node].style.scrolls

  if frame.scrolls:
    frame.scrollBody = ui.openScrollBox(hash("body"), state.scroll, [windowBodyClass], [], automatic, automatic)
    return

  frame.plainBody = ui.boxAt(hash("body"), "", [windowBodyClass], [])


proc openWindow*(ui: var Ui; site: Id; state: var WindowState; title: string; class: openArray[Class]; style: openArray[Property]): WindowFrame =
  if not state.open:
    return

  let id = ui.scopedId(site)
  ui.adoptMeasured(state, id)
  ui.bringToFront(state, id)
  result.shown = true
  result.frame = ui.openWindowFrame(id, state)
  let front = id == ui.frontWindow
  result.window = ui.openBox(ui.scopedId(hash("window")), "", withClass(windowClass, class), @style & state.sizeProperties, false, front)
  let windowStyle = ui.nodes[result.window.node].style
  ui.beginResize(state, result.frame)

  if result.frame.resizing(state, windowStyle):
    ui.resize(state, windowStyle)

  ui.showResizeCursor(result.frame, state, windowStyle)

  ui.applySize(result.window, state)
  ui.fitScreen(result.window)
  let title = ui.titleBar(state, title)
  result.closed = title.closed
  ui.drag(state, title.bar)
  ui.keepOnScreen(state, id)
  ui.pin(result.frame, state, windowStyle)

  if result.closed:
    state.open = false

  result.expanded = not state.collapsed

  if result.expanded:
    ui.openWindowBody(result, state)


proc closeWindowBody(ui: var Ui; frame: WindowFrame; state: var WindowState) =
  if frame.scrolls:
    ui.closeScrollBox(frame.scrollBody, state.scroll)
    return

  ui.closeBox(frame.plainBody)


proc closeWindow*(ui: var Ui; frame: WindowFrame; state: var WindowState): Handle {.discardable.} =
  if not frame.shown:
    return

  if frame.expanded:
    ui.closeWindowBody(frame, state)

  ui.closeBox(frame.window)
  result = ui.closeBox(frame.frame)
  result.closed = frame.closed


template window*(ui: var Ui; state: var WindowState; title: string; class: openArray[Class]; style: openArray[Property]; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let windowFrame = ui.openWindow(id, state, title, class, style)

  if windowFrame.expanded:
    body

  ui.closeWindow(windowFrame, state)


template window*(ui: var Ui; state: var WindowState; title: string; body: untyped): Handle =
  ui.window(state, title, [], [], body)


template window*(ui: var Ui; state: var WindowState; title: string; class: openArray[Class]; body: untyped): Handle =
  ui.window(state, title, class, [], body)


template window*(ui: var Ui; state: var WindowState; title: string; style: openArray[Property]; body: untyped): Handle =
  ui.window(state, title, [], style, body)


proc openTabsPanel(ui: var Ui; frame: var TabsFrame; state: var TabsState) =
  frame.scrolls = ui.nodes[frame.root.node].style.scrolls

  if frame.scrolls:
    frame.scrollBody = ui.openScrollBox(hash("panel"), state.scroll, [tabPanelClass], [], automatic, automatic)
    return

  frame.plainBody = ui.boxAt(hash("panel"), "", [tabPanelClass], [])


proc openTabs*(ui: var Ui; site: Id; state: var TabsState; orientation: Orientation; class: openArray[Class]; style: openArray[Property]) =
  var frame = TabsFrame(orientation: orientation, previous: state.order, shown: state.shown)

  if state.selected in state.order:
    frame.selected = state.selected

  frame.root = ui.boxAt(ui.scopedId(site), "", tabsClass.orientedClasses(orientation, class), style)
  frame.reorderable = ui.nodes[frame.root.node].style.reorderable
  let strip = ui.boxAt(hash("strip"), "", [tabStripClass], [])
  frame.strip = strip.node
  ui.closeBox(strip)
  ui.openTabsPanel(frame, state)
  ui.tabFrames.add frame


proc request(frame: var TabsFrame; id: Id) =
  if frame.drawn == 0:
    frame.selected = id
    return

  frame.pending = id


proc claim(frame: var TabsFrame; id: Id; requested: bool) =
  if requested or frame.selected == 0:
    frame.request(id)


proc neighbourOf(order: seq[Id]; id: Id; present: seq[Id]): Id =
  let index = order.find(id)

  for candidate in order[index + 1 .. ^1]:
    if candidate in present:
      return candidate

  for candidate in order[0 ..< max(index, 0)].reversed:
    if candidate in present:
      return candidate


proc dropTab(frame: var TabsFrame; id: Id) =
  if frame.selected == id:
    frame.request(neighbourOf(frame.previous, id, frame.previous))


proc tabLabel(ui: var Ui; label: string; checked: bool) =
  let caption = ui.boxAt(hash("label"), label, [textClass, tabLabelClass], [], checked)
  ui.closeBox(caption)


proc tabClose(ui: var Ui; checked: bool): bool =
  let id = ui.scopedId(hash("close"))
  result = ui.clickedAt(id, [tabCloseClass], [], checked)
  let button = ui.openBox(id, "", [tabCloseClass], [], checked)
  ui.part("mark", widgetMarkClass, [])
  ui.closeBox(button)


proc track(frame: var TabsFrame; handle: Handle) =
  frame.seen.add handle.id
  frame.nodes.add handle.node

  if frame.reorderable and handle.held:
    frame.dragged = handle.id


proc showTab(frame: var TabsFrame; handle: var Handle) =
  handle.checked = frame.selected == handle.id

  if not handle.checked:
    return

  frame.drawn = handle.id
  handle.changed = handle.id != frame.shown


proc tabButton(ui: var Ui; frame: var TabsFrame; id: Id; label: string; select, closable: bool): Handle =
  let peeked = ui.peekAt(id, [tabClass], [], frame.selected == id)
  frame.claim(id, select or peeked.mouseDown)
  result = ui.openBox(id, "", [tabClass], [], frame.selected == id)
  ui.tabLabel(label, result.checked)
  result.closed = closable and ui.tabClose(result.checked)
  ui.closeBox(result)


proc openTab*(ui: var Ui; site: Id; label: string; select, closable: bool; class: openArray[Class]; style: openArray[Property]): Handle =
  let id = ui.scopedId(hash((site, hash(label))))
  var frame = ui.tabFrames.pop()
  ui.stack.add frame.strip
  result = ui.tabButton(frame, id, label, select, closable)
  ui.stack.setLen(ui.stack.len - 1)
  frame.track(result)

  if result.closed:
    frame.dropTab(id)

  frame.showTab(result)
  ui.tabFrames.add frame

  if result.checked:
    discard ui.openBox(hash((id, hash("content"))), "", withClass(tabContentClass, class), style, false)


proc closeTab*(ui: var Ui; handle: Handle): Handle {.discardable.} =
  if handle.checked:
    ui.closeBox(handle)

  handle


proc closeTabsPanel(ui: var Ui; frame: TabsFrame; state: var TabsState) =
  if frame.scrolls:
    ui.closeScrollBox(frame.scrollBody, state.scroll)
    return

  ui.closeBox(frame.plainBody)


proc mergedOrder(frame: TabsFrame): seq[Id] =
  if not frame.reorderable:
    return frame.seen

  for id in frame.previous:
    if id in frame.seen:
      result.add id

  for id in frame.seen:
    if id notin result:
      result.add id


proc along(point: Vec2; orientation: Orientation): float32 =
  if orientation == horizontal:
    return point.x

  point.y


proc center(ui: Ui; id: Id; orientation: Orientation): float32 =
  let bounds = ui.previousBounds.getOrDefault(id)
  along(bounds.position + bounds.size / 2, orientation)


proc dragTab(ui: Ui; order: var seq[Id]; frame: TabsFrame) =
  let index = order.find(frame.dragged)

  if index < 0:
    return

  let point = ui.mouse.position.along(frame.orientation)

  if index > 0 and point < ui.center(order[index - 1], frame.orientation):
    swap(order[index], order[index - 1])
    return

  if index < order.high and point > ui.center(order[index + 1], frame.orientation):
    swap(order[index], order[index + 1])


proc link(ui: var Ui; strip, previous, node: int) =
  ui.nodes[node].next = -1

  if previous < 0:
    ui.nodes[strip].firstChild = node
    return

  ui.nodes[previous].next = node


proc relink(ui: var Ui; frame: TabsFrame; order: seq[Id]) =
  var previous = -1

  for id in order:
    let node = frame.nodes[frame.seen.find(id)]
    ui.link(frame.strip, previous, node)
    previous = node

  ui.nodes[frame.strip].lastChild = previous


proc settled(frame: TabsFrame): Id =
  if frame.pending != 0:
    return frame.pending

  if frame.selected in frame.seen:
    return frame.selected

  neighbourOf(frame.previous, frame.selected, frame.seen)


proc closeTabs*(ui: var Ui; state: var TabsState): Handle {.discardable.} =
  let frame = ui.tabFrames.pop()

  if frame.drawn != frame.shown:
    state.scroll = vec2(0, 0)

  ui.closeTabsPanel(frame, state)
  var order = frame.mergedOrder
  ui.dragTab(order, frame)

  if frame.reorderable:
    ui.relink(frame, order)

  state.order = order
  state.selected = frame.settled
  state.shown = frame.drawn
  ui.closeBox(frame.root)


template tabs*(ui: var Ui; state: var TabsState; orientation: Orientation; class: openArray[Class]; style: openArray[Property]; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.openTabs(id, state, orientation, class, style)
  body
  ui.closeTabs(state)


template tabs*(ui: var Ui; state: var TabsState; body: untyped): Handle =
  ui.tabs(state, horizontal, [], [], body)


template tabs*(ui: var Ui; state: var TabsState; class: openArray[Class]; body: untyped): Handle =
  ui.tabs(state, horizontal, class, [], body)


template tabs*(ui: var Ui; state: var TabsState; class: openArray[Class]; style: openArray[Property]; body: untyped): Handle =
  ui.tabs(state, horizontal, class, style, body)


template tabs*(ui: var Ui; state: var TabsState; orientation: Orientation; body: untyped): Handle =
  ui.tabs(state, orientation, [], [], body)


template tab*(ui: var Ui; label: string; select, closable: bool; class: openArray[Class]; style: openArray[Property]; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let tabHandle = ui.openTab(id, label, select, closable, class, style)

  if tabHandle.checked:
    body

  ui.closeTab(tabHandle)


template tab*(ui: var Ui; label: string; body: untyped): Handle =
  ui.tab(label, false, false, [], [], body)


template tab*(ui: var Ui; label: string; class: openArray[Class]; body: untyped): Handle =
  ui.tab(label, false, false, class, [], body)


template tab*(ui: var Ui; label: string; class: openArray[Class]; style: openArray[Property]; body: untyped): Handle =
  ui.tab(label, false, false, class, style, body)


template tab*(ui: var Ui; label: string; select, closable: bool; body: untyped): Handle =
  ui.tab(label, select, closable, [], [], body)


proc inGrip(bounds: Bounds; point: Vec2): bool =
  let inset = vec2(bounds.grip, bounds.grip)
  bounds.grip > 0 and not contains(bounds.position + inset, bounds.size - inset * 2, point)


proc gripOwner(ui: Ui; id: Id; point: Vec2): Id =
  var current = id

  while current != 0 and current in ui.previousBounds:
    let bounds = ui.previousBounds[current]

    if bounds.window and bounds.inGrip(point):
      return current

    if bounds.floating:
      return id

    current = bounds.parent

  id


proc hitAt(ui: Ui; point: Vec2): Id =
  for index in countdown(ui.previousOrder.high, 0):
    let id = ui.previousOrder[index]

    if ui.previousBounds[id].contains(point):
      return id


proc topmost(ui: Ui; point: Vec2): Id =
  ui.gripOwner(ui.hitAt(point), point)


proc chain(ui: Ui; id: Id): HashSet[Id] =
  var current = id

  while current != 0 and current in ui.previousBounds:
    result.incl current
    current = ui.previousBounds[current].parent


proc scrollTargetOf(ui: Ui; id: Id): Id =
  var current = id

  while current != 0 and current in ui.previousBounds:
    if ui.previousBounds[current].scrollable:
      return current

    current = ui.previousBounds[current].parent


proc hitTest(ui: var Ui) =
  ui.hoverId = ui.topmost(ui.mouse.position)
  ui.hoverChain = ui.chain(ui.hoverId)
  ui.scrollTarget = ui.scrollTargetOf(ui.hoverId)

  for button, state in ui.mouse.buttons:
    ui.pressIds[button] = 0
    ui.releaseIds[button] = 0
    ui.pressChains[button].clear()

    if state.pressed:
      ui.pressIds[button] = ui.topmost(state.pressPosition)
      ui.pressChains[button] = ui.chain(ui.pressIds[button])
      ui.activeIds[button] = ui.pressIds[button]

    if state.released:
      ui.releaseIds[button] = ui.hoverId


proc beginInput(mouse: var Mouse) =
  mouse.scroll = vec2(0, 0)

  for state in mouse.buttons.mitems:
    state.pressed = false
    state.released = false


proc apply(mouse: var Mouse; event: Event) =
  case event.kind
  of mouseMove:
    mouse.position = event.position
  of mouseDown:
    mouse.buttons[event.button].down = true
    mouse.buttons[event.button].pressed = true
    mouse.buttons[event.button].pressPosition = mouse.position
  of mouseUp:
    mouse.buttons[event.button].down = false
    mouse.buttons[event.button].released = true
  of mouseScroll:
    mouse.scroll += event.delta


proc beginFrame*(ui: var Ui; events: seq[Event]; size: Vec2; scale: float32) =
  ui.size = size
  ui.scale = scale
  ui.atlas.prepare(scale)
  ui.mouse.beginInput()
  ui.mouseCursor = arrowCursor

  for event in events:
    ui.mouse.apply(event)

  ui.hitTest()
  ui.drawList.clear()
  ui.nodes.setLen(0)
  ui.stack.setLen(0)
  ui.stack.add ui.nodes.append newNode(0, -1, "", [], TextShape(), ComputedStyle())
  ui.scopes.setLen(0)
  ui.scopes.add 0
  ui.used.clear()

proc recordBounds(ui: var Ui) =
  var clips = newSeq[ClipRect](ui.nodes.len)
  clips[0] = ClipRect(position: vec2(0, 0), size: ui.size)
  ui.currentBounds[ui.nodes[0].id] = Bounds(size: ui.size, clip: clips[0])

  for index in 1 ..< ui.nodes.len:
    let node = ui.nodes[index]
    let clip = if node.kind == overlayNode: clips[0] else: clips[node.parent]
    clips[index] = if node.style.overflow == hidden: clip.intersect(node.paddingBox) else: clip
    let parent = ui.nodes[node.parent].id
    ui.currentBounds[node.id] = Bounds(
      parent: parent,
      position: node.position,
      size: node.size,
      clip: clip,
      content: node.content,
      scrollable: node.scrollable,
      floating: node.kind == overlayNode,
      window: node.window,
      grip: node.grip
    )


proc lookup(ui: Ui; id: Id): Bounds =
  if id in ui.indices:
    let node = ui.nodes[ui.indices[id]]
    return Bounds(position: node.position, size: node.size)

  ui.previousBounds.getOrDefault(id)


proc resolve(ui: Ui; anchor: Anchor; parent: Id): Vec2 =
  let target = if anchor.kind == parentAnchor: parent else: anchor.target
  let bounds = ui.lookup(target)
  bounds.position + bounds.size * anchor.fraction + anchor.offset


proc spanPieces(ui: Ui; current, next: Knot; parent: Id; tolerance: float32): seq[CurvePiece] =
  let start = ui.resolve(current.point, parent)
  let finish = ui.resolve(next.point, parent)
  let after = ui.resolve(current.after, parent)
  let before = ui.resolve(next.before, parent)
  let hasAfter = current.after.kind != noAnchor
  let hasBefore = next.before.kind != noAnchor
  spanPieces(start, after, before, finish, hasAfter, hasBefore, tolerance)


proc linePieces(ui: Ui; node: Node): seq[CurvePiece] =
  let parent = ui.nodes[node.parent].id
  let tolerance = 0.25 / ui.scale

  for index in 0 ..< node.knots.len - 1:
    result.add ui.spanPieces(node.knots[index], node.knots[index + 1], parent, tolerance)


proc drawLine(ui: var Ui; node: Node; clip: ClipRect) =
  let pieces = ui.linePieces(node)
  let reach = node.style.strokeWidth * 0.5 + lineSlop
  let parent = ui.nodes[node.parent].id
  ui.currentBounds[node.id] = Bounds(parent: parent, clip: clip, pieces: pieces, reach: reach)

  if clip.isEmpty or node.style.stroke.a <= 0:
    return

  ui.drawList.clip = clip.scaled(ui.scale)
  let dash = node.style.dash

  if dash.spacing <= 0:
    ui.drawList.addCurve(pieces, node.style.stroke, node.style.strokeWidth, ui.scale)
    return

  for run in pieces.dashRuns(dash.length, dash.spacing):
    ui.drawList.addCurve(run.pieces, node.style.stroke, node.style.strokeWidth, ui.scale, dash.roundness, run.startTangent, run.finishTangent)


proc hittable(node: Node): bool =
  not node.style.disabled and not node.style.clickThrough


proc drawNode(ui: var Ui; index: int) =
  let node = ui.nodes[index]
  let clip = ui.currentBounds[node.id].clip

  if node.hittable:
    ui.currentOrder.add node.id

  if node.kind == lineNode:
    ui.drawLine(node, clip)
    return

  if clip.isEmpty:
    return

  ui.drawList.clip = clip.scaled(ui.scale)
  ui.drawBox(node.position, node.size, node.style)

  if node.text.len > 0:
    ui.drawText(node.textPosition, node)


proc position(ui: Ui; placement: Placement; size: Vec2; parent: Id): Vec2 =
  ui.resolve(placement.target, parent) - size * placement.pivot


proc flipped(placement: Placement): Placement =
  result = placement
  result.target.fraction = vec2(1, 1) - placement.target.fraction
  result.target.offset = -placement.target.offset
  result.pivot = vec2(1, 1) - placement.pivot


proc overflow(position, size, screen: Vec2): Vec2 =
  max(-position, vec2(0, 0)) + max(position + size - screen, vec2(0, 0))


proc place(ui: Ui; node: Node; size: Vec2): Vec2 =
  let parent = ui.nodes[node.parent].id
  let preferred = ui.position(node.placement, size, parent)
  let opposite = ui.position(node.placement.flipped, size, parent)
  let preferredOverflow = overflow(preferred, size, ui.size)
  let oppositeOverflow = overflow(opposite, size, ui.size)
  vec2(
    if oppositeOverflow.x < preferredOverflow.x: opposite.x else: preferred.x,
    if oppositeOverflow.y < preferredOverflow.y: opposite.y else: preferred.y
  )


proc floatingPosition(ui: Ui; node: Node; size: Vec2): Vec2 =
  if not node.window:
    return ui.place(node, size)

  if node.centered:
    return (ui.size - size) / 2

  node.origin


proc layoutOverlays(ui: var Ui) =
  for index in 1 ..< ui.nodes.len:
    if ui.nodes[index].kind == overlayNode:
      let size = ui.nodes.measureOverlay(index, ui.size.x)
      let position = ui.floatingPosition(ui.nodes[index], size)
      ui.nodes.arrangeOverlay(index, position, size)


proc owners(ui: Ui): seq[int] =
  result = newSeq[int](ui.nodes.len)

  for index in 1 ..< ui.nodes.len:
    let node = ui.nodes[index]
    result[index] = if node.kind == overlayNode: index else: result[node.parent]


proc windowOrders(ui: Ui): seq[int] =
  result = newSeq[int](ui.nodes.len)

  for index in 1 ..< ui.nodes.len:
    let node = ui.nodes[index]
    result[index] = if node.window: node.order else: result[node.parent]


proc layerRoots(ui: Ui): seq[int] =
  let orders = ui.windowOrders
  var overlays: seq[(int, int, int)]

  for index in 1 ..< ui.nodes.len:
    if ui.nodes[index].kind == overlayNode:
      overlays.add (ui.nodes[index].style.layer, orders[index], index)

  overlays.sort()
  result = @[0]

  for overlay in overlays:
    result.add overlay[2]


proc trackWindow(ui: var Ui; node: Node) =
  if not node.window:
    return

  ui.currentFrontWindow = node.id
  ui.currentTopOrder = max(ui.currentTopOrder, node.order)


proc trackWindows(ui: var Ui; roots: openArray[int]) =
  ui.currentFrontWindow = 0
  ui.currentTopOrder = 0

  for root in roots:
    ui.trackWindow(ui.nodes[root])


proc drawLayers(ui: var Ui) =
  let owners = ui.owners
  var members = newSeq[seq[int]](ui.nodes.len)

  for index in 1 ..< ui.nodes.len:
    members[owners[index]].add index

  let roots = ui.layerRoots
  ui.trackWindows(roots)

  for root in roots:
    for index in members[root]:
      ui.drawNode(index)


proc uploadPage(ui: var Ui; page: Page; texture: uint32; format: TextureFormat) =
  if not page.dirty:
    return

  let region = page.region
  ui.drawList.textureUpdates.add TextureUpdate(
    texture: texture,
    format: format,
    width: page.size,
    height: page.size,
    pixels: cast[ptr UncheckedArray[uint8]](addr page.pixels[0]),
    allocate: page.resized,
    region: TextureRegion(x: region.x, y: region.y, width: region.width, height: region.height)
  )
  page.clean()


proc uploadImage(ui: var Ui; index: int) =
  let image = ui.atlas.images[index]

  if image.pixels.len == 0:
    return

  ui.drawList.textureUpdates.add TextureUpdate(
    texture: imageTexture(index),
    format: rgba,
    width: image.width,
    height: image.height,
    pixels: cast[ptr UncheckedArray[uint8]](addr ui.atlas.images[index].pixels[0]),
    allocate: true
  )


proc uploadImages(ui: var Ui) =
  for index in ui.atlas.removedImages:
    ui.drawList.textureUpdates.add TextureUpdate(texture: imageTexture(index), release: true)

  for index in ui.atlas.addedImages:
    ui.uploadImage(index)

  for (index, handle) in ui.atlas.attachedImages:
    ui.drawList.textureUpdates.add TextureUpdate(texture: imageTexture(index), native: true, handle: handle)

  ui.atlas.removedImages.setLen(0)
  ui.atlas.addedImages.setLen(0)
  ui.atlas.attachedImages.setLen(0)


proc endFrame*(ui: var Ui): DrawList =
  ui.indices.clear()

  for index, node in ui.nodes:
    ui.indices[node.id] = index

  ui.nodes.layout(ui.size)
  ui.layoutOverlays()
  ui.recordBounds()
  ui.drawLayers()

  ui.uploadPage(ui.atlas.alpha, atlasTexture, alpha)
  ui.uploadPage(ui.atlas.color, colorTexture, rgba)
  ui.uploadImages()
  for button, state in ui.mouse.buttons:
    if state.released:
      ui.activeIds[button] = 0

  swap(ui.previousBounds, ui.currentBounds)
  ui.currentBounds.clear()
  swap(ui.previousOrder, ui.currentOrder)
  ui.currentOrder.setLen(0)
  ui.frontWindow = ui.currentFrontWindow
  ui.topOrder = ui.currentTopOrder
  ui.drawList

template frame*(ui: var Ui; events: seq[Event]; size: Vec2; scale: float32; body: untyped): DrawList =
  ui.beginFrame(events, size, scale)
  try:
    body
  finally:
    discard
  ui.endFrame()

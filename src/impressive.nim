import std/hashes
import std/macros
import std/tables
import std/unicode
import vmath
import chroma
import impressive/drawlist
import impressive/style
import impressive/text
import impressive/layout
import impressive/theme

export vmath
export chroma
export drawlist
export style
export theme
export text.Atlas, text.Font, text.FontId, text.newAtlas, text.font, text.toSize, text.`==`

type
  MouseButton* = enum
    left, right, middle

  EventKind* = enum
    mouseMove, mouseDown, mouseUp

  Event* = object
    case kind*: EventKind
    of mouseMove:
      position*: Vec2
    of mouseDown, mouseUp:
      button*: MouseButton

  Mouse = object
    position: Vec2
    down: bool
    pressed: bool
    released: bool
    pressPosition: Vec2

  Id* = Hash

  Handle* = object
    id: Id
    node: int
    hovered: bool
    pressed: bool
    clicked: bool

  Bounds = object
    position: Vec2
    size: Vec2
    clip: ClipRect

  Ui* = object
    size: Vec2
    scale: float32
    mouse: Mouse
    activeId: Id
    previousBounds: Table[Id, Bounds]
    currentBounds: Table[Id, Bounds]
    nodes: seq[Node]
    stack: seq[int]
    scopes: seq[Id]
    used: Table[Id, int]
    atlas: Atlas
    theme: Theme
    drawList: DrawList

const atlasTexture = 1'u32

proc newImpressive*(atlas: Atlas; theme: Theme = nil): Ui =
  Ui(atlas: atlas, theme: theme, mouse: Mouse(position: vec2(-Inf, -Inf)), drawList: DrawList())

proc `theme=`*(ui: var Ui; theme: Theme) =
  ui.theme = theme

proc id*(handle: Handle): Id =
  handle.id

proc hovered*(handle: Handle): bool =
  handle.hovered

proc pressed*(handle: Handle): bool =
  handle.pressed

proc clicked*(handle: Handle): bool =
  handle.clicked

proc callSiteId*(file: string; line, column: int): Id =
  hash((file, line, column))

macro callSite*(node: typed): Id =
  let info = node.lineInfoObj
  newLit(callSiteId(info.filename, info.line, info.column))


proc radiiOf(style: ComputedStyle): Vec4 =
  let radius = style.radius
  vec4(radius.topLeft, radius.topRight, radius.bottomRight, radius.bottomLeft)

proc drawBox(ui: var Ui; position, size: Vec2; style: ComputedStyle) =
  let white = ui.atlas.whiteUv
  let radii = style.radiiOf
  if style.background.a > 0:
    ui.drawList.addQuad(position * ui.scale, size * ui.scale, white, white, style.background, radii * ui.scale, atlasTexture)
  if style.border > 0 and style.borderColor.a > 0:
    ui.drawList.addQuad(position * ui.scale, size * ui.scale, white, white, style.borderColor, radii * ui.scale, atlasTexture, style.border * ui.scale)

proc shape(ui: Ui; text: string; style: ComputedStyle): TextShape =
  if text.len > 0 and ui.atlas.hasFonts:
    result = ui.atlas.shape(style.font, text, style.fontSize)

proc drawRun(ui: var Ui; pen: var Vec2; text: string; style: ComputedStyle; pixelSize: float32) =
  var previous = Rune(0)
  for rune in text.runes:
    if previous.int32 != 0:
      pen.x += ui.atlas.kerning(style.font, previous, rune, pixelSize)
    let glyph = ui.atlas.glyph(style.font, rune, style.fontSize)
    if glyph.size.x > 0 and glyph.size.y > 0:
      var origin = pen + glyph.offset
      if glyph.exact:
        origin = vec2(round(origin.x), round(origin.y))
      ui.drawList.addQuad(origin, glyph.size, glyph.uv0, glyph.uv1, style.textColor, vec4(0, 0, 0, 0), atlasTexture)
    pen.x += glyph.advance
    previous = rune

proc drawText(ui: var Ui; position: Vec2; node: Node) =
  if not ui.atlas.hasFonts:
    return
  let style = node.style
  let pixelSize = style.fontSize * ui.scale
  let metrics = ui.atlas.lineMetrics(style.font, pixelSize)
  for index, line in node.lines:
    let top = position.y + node.shape.lineAdvance * index.float32
    var pen = vec2(position.x * ui.scale, top * ui.scale + metrics.ascent)
    let first = node.shape.offsets[line.first]
    let last = node.shape.offsets[line.last]
    ui.drawRun(pen, node.text[first ..< last], style, pixelSize)
    if line.ellipsis:
      ui.drawRun(pen, node.shape.ellipsis, style, pixelSize)

proc contains(position, size, point: Vec2): bool =
  point.x >= position.x and point.y >= position.y and
    point.x < position.x + size.x and point.y < position.y + size.y

proc contains(bounds: Bounds; point: Vec2): bool =
  contains(bounds.position, bounds.size, point) and contains(bounds.clip.position, bounds.clip.size, point)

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

proc boxAt*(ui: var Ui; site: Id; text: string; class: openArray[Class]; style: openArray[Property]): Handle {.discardable.} =
  let id = ui.scopedId(site)
  result.id = id
  if id in ui.previousBounds:
    let bounds = ui.previousBounds[id]
    result.hovered = bounds.contains(ui.mouse.position)
    if ui.mouse.pressed and bounds.contains(ui.mouse.pressPosition):
      ui.activeId = id
  result.pressed = ui.activeId == id and ui.mouse.down
  if ui.mouse.released and ui.activeId == id:
    result.clicked = result.hovered
    ui.activeId = 0
  let parent = ui.stack[^1]
  let computed = compute(ui.theme, class, ui.nodes[parent].classes, style, result.hovered, result.pressed)
  result.node = ui.nodes.append newNode(id, parent, text, class, ui.shape(text, computed), computed)
  ui.stack.add result.node
  ui.scopes.add id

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

proc beginFrame*(ui: var Ui; events: seq[Event]; size: Vec2; scale: float32) =
  ui.size = size
  ui.scale = scale
  ui.atlas.prepare(scale)
  ui.mouse.pressed = false
  ui.mouse.released = false
  for event in events:
    case event.kind
    of mouseMove:
      ui.mouse.position = event.position
    of mouseDown:
      if event.button == left:
        ui.mouse.down = true
        ui.mouse.pressed = true
        ui.mouse.pressPosition = ui.mouse.position
    of mouseUp:
      if event.button == left:
        ui.mouse.down = false
        ui.mouse.released = true
  ui.drawList.clear()
  ui.nodes.setLen(0)
  ui.stack.setLen(0)
  ui.stack.add ui.nodes.append newNode(0, -1, "", [], TextShape(), ComputedStyle())
  ui.scopes.setLen(0)
  ui.scopes.add 0
  ui.used.clear()

proc endFrame*(ui: var Ui): DrawList =
  ui.nodes.layout(ui.size)
  var clips = newSeq[ClipRect](ui.nodes.len)
  clips[0] = ClipRect(position: vec2(0, 0), size: ui.size)
  for index in 1 ..< ui.nodes.len:
    let node = ui.nodes[index]
    let clip = clips[node.parent]
    clips[index] = if node.style.overflow == hidden: clip.intersect(node.paddingBox) else: clip
    ui.currentBounds[node.id] = Bounds(position: node.position, size: node.size, clip: clip)
    if clip.isEmpty:
      continue
    ui.drawList.clip = clip.scaled(ui.scale)
    ui.drawBox(node.position, node.size, node.style)
    if node.text.len > 0:
      ui.drawText(node.textPosition, node)
  if ui.atlas.dirty:
    ui.drawList.textureUpdates.add TextureUpdate(
      texture: atlasTexture,
      width: ui.atlas.size,
      height: ui.atlas.size,
      pixels: cast[ptr UncheckedArray[uint8]](addr ui.atlas.pixels[0])
    )
    ui.atlas.dirty = false
  if ui.mouse.released:
    ui.activeId = 0
  swap(ui.previousBounds, ui.currentBounds)
  ui.currentBounds.clear()
  ui.drawList

template frame*(ui: var Ui; events: seq[Event]; size: Vec2; scale: float32; body: untyped): DrawList =
  ui.beginFrame(events, size, scale)
  try:
    body
  finally:
    discard
  ui.endFrame()

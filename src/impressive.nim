import std/hashes
import vmath
import chroma
import impressive/drawlist

export vmath
export chroma
export drawlist

type
  Radii* = object
    topLeft*, topRight*, bottomRight*, bottomLeft*: float32

  Style* = ref object
    background*: Color = color(1, 1, 1, 1)
    radius*: Radii
    width*, height*: float32
    hover*, active*, focus*, disabled*: Style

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
    hovered: bool
    pressed: bool
    clicked: bool

  Ui* = object
    size: Vec2
    scale: float32
    mouse: Mouse
    activeId: Id
    drawList: DrawList

proc newImpressive*(): Ui =
  Ui(drawList: DrawList())

proc hovered*(handle: Handle): bool =
  handle.hovered

proc pressed*(handle: Handle): bool =
  handle.pressed

proc clicked*(handle: Handle): bool =
  handle.clicked

proc callSiteId*(file: string; line, column: int): Id =
  hash((file, line, column))

proc boxSize(ui: Ui; style: Style): Vec2 =
  vec2(
    if style.width > 0: style.width else: ui.size.x,
    if style.height > 0: style.height else: ui.size.y
  )

proc drawBox(ui: var Ui; position, size: Vec2; style: Style) =
  let radius = style.radius
  let radii = vec4(radius.topLeft, radius.topRight, radius.bottomRight, radius.bottomLeft)
  ui.drawList.addBox(position * ui.scale, size * ui.scale, style.background, radii * ui.scale)

proc contains(position, size, point: Vec2): bool =
  point.x >= position.x and point.y >= position.y and
    point.x < position.x + size.x and point.y < position.y + size.y

proc box*(ui: var Ui; style: Style = nil) =
  let style = if style.isNil: Style() else: style
  ui.drawBox(vec2(0, 0), ui.boxSize(style), style)

proc buttonAt*(ui: var Ui; id: Id; label: string; style: Style = nil): Handle {.discardable.} =
  let style = if style.isNil: Style() else: style
  let position = vec2(0, 0)
  let size = ui.boxSize(style)
  result.id = id
  result.hovered = contains(position, size, ui.mouse.position)
  if ui.mouse.pressed and contains(position, size, ui.mouse.pressPosition):
    ui.activeId = id
  result.pressed = ui.activeId == id and ui.mouse.down
  if ui.mouse.released and ui.activeId == id:
    result.clicked = result.hovered
    ui.activeId = 0
  ui.drawBox(position, size, style)

template button*(ui: var Ui; label: string; style: Style = nil): Handle =
  const site = instantiationInfo(-1, true)
  ui.buttonAt(callSiteId(site.filename, site.line, site.column), label, style)

proc beginFrame*(ui: var Ui; events: seq[Event]; size: Vec2; scale: float32) =
  ui.size = size
  ui.scale = scale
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

proc endFrame*(ui: var Ui): DrawList =
  if ui.mouse.released:
    ui.activeId = 0
  ui.drawList

template frame*(ui: var Ui; events: seq[Event]; size: Vec2; scale: float32; body: untyped): DrawList =
  ui.beginFrame(events, size, scale)
  try:
    body
  finally:
    discard
  ui.endFrame()

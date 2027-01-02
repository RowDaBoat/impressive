{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/algorithm
import std/hashes
import std/macros
import std/monotimes
import std/options
import std/sets
import std/tables
import std/unicode
import vmath
import chroma
import drawlist
import style
import text
import layout
import theme
import image
import curve
import stroke
import gizmoscene
import gizmopaint
import transform
import colr
import icons
import payloads

export vmath
export chroma
export drawlist
export style
export theme
export image
export transform.perspective
export icons
export payloads.Files, payloads.Url, payloads.Text, payloads.DragContent
export curve.Anchor, curve.AnchorKind, curve.Knot, curve.anchor, curve.knot
export layout.Placement
export colr.ColorGlyph, colr.ColorRasterizer, colr.colrRasterizer
export text.Atlas, text.Font, text.FontId, text.newAtlas, text.add, text.remove,
  text.attach, text.font, text.fontFace, text.toSize, text.`==`

type
  MouseButton* = enum
    left, right, middle

  EventKind* = enum
    mouseMove, mouseDown, mouseUp, mouseScroll, keyDown, character, dragMove, dragLeave, dragRelease

  Modifier* = enum
    shift, control, alt, super

  Key* = enum
    backspaceKey, deleteKey, leftKey, rightKey, upKey, downKey, homeKey, endKey, pageUpKey, pageDownKey,
    enterKey, escapeKey, tabKey, spaceKey, aKey, cKey, vKey, xKey, zKey

  Event* = object
    modifiers*: set[Modifier]
    time*: float64
    case kind*: EventKind
    of mouseMove:
      position*: Vec2
    of mouseDown, mouseUp:
      button*: MouseButton
    of mouseScroll:
      delta*: Vec2
      pixels*: Vec2
    of keyDown:
      key*: Key
    of character:
      rune*: Rune
    of dragMove, dragRelease:
      place*: Vec2
      content*: DragContent
    of dragLeave:
      discard

  ButtonState = object
    down: bool
    pressed: bool
    released: bool
    pressPosition: Vec2
    pressModifiers: set[Modifier]
    pressTime: float64
    clicks: int

  Mouse = object
    position: Vec2
    motion: Vec2
    scroll: Vec2
    scrollPixels: Vec2
    shift: bool
    modifiers: set[Modifier]
    buttons: array[MouseButton, ButtonState]

  Pointer = object
    position: Vec2
    motion: Vec2
    presses: array[MouseButton, Vec2]

  OuterPointer = object
    node: int
    pointer: Pointer

  Space = object
    parent: int
    matrix: Mat3
    world: Mat3
    inverse: Mat3
    invertible: bool
    bounds: ClipRect
    content: ClipRect

  SpacePoint = object
    found: bool
    point: Vec2

  Id* = Hash

  Handle* = object
    id: Id
    node: int
    hovered: bool
    scrollDelta: Vec2
    pressedButtons: set[MouseButton]
    heldButtons: set[MouseButton]
    clickedButtons: set[MouseButton]
    clickCounts: array[MouseButton, int]
    downButtons: set[MouseButton]
    upButtons: set[MouseButton]
    dismissedButtons: set[MouseButton]
    pointerMotion: Vec2
    pressPoints: array[MouseButton, Vec2]
    changed: bool
    checked: bool
    closed: bool
    front: bool
    selected: bool
    activated: bool
    focused: bool
    submitted: bool
    hoveredLink: string
    clickedLink: string
    dragged: bool
    dropTarget: bool

  DropCandidate = object
    id: Id
    accepts: proc (payload: ref RootObj): bool {.nimcall.}

  ContentDrag = ref object of RootObj
    content: DragContent

  DragDrop = object
    source: Id
    outgoing: DragContent
    outside: ContentDrag
    dropped: bool
    payload: ref RootObj
    target: Id
    released: bool
    cancelled: bool
    sources: HashSet[Id]
    previousSources: HashSet[Id]
    candidates: seq[DropCandidate]
    previousCandidates: seq[DropCandidate]
    targets: HashSet[Id]

  Orientation* = enum
    horizontal, vertical

  ScrollBarLink = object
    port: Id
    axis: Orientation

  FocusGroup = object
    id: Id
    axes: set[Orientation]
    follow: bool

  FocusStop = object
    id: Id
    trap: Id
    group: FocusGroup
    checked: bool
    typing: bool

  FocusReturn = object
    trap: Id
    target: Id

  CullRecord = object
    known: bool
    held: bool
    pinned: bool
    size: Vec2
    parentSize: Vec2
    inner: Vec2
    stops: seq[FocusStop]
    ids: seq[Id]

  CulledBox = object
    id: Id
    node: int

  CulledFrame* = object
    box: Handle
    built: bool
    dynamic: bool
    firstNode: int
    firstStop: int
    firstCulled: int

  ScrollFrame* = object
    root: Handle
    body: Handle
    viewport: Handle
    offset: Vec2
    content: Vec2
    view: Vec2
    shift: Vec2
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

  DockKind* = enum
    dockTabsKind, dockSplitKind

  DockNode* = object
    kind*: DockKind
    orientation*: Orientation
    ratio*: float32
    children*: seq[DockNode]
    tabs*: seq[string]
    active*: string
    gap*: bool
    vacant: bool

  DockFloat* = object
    root*: DockNode
    window*: WindowState
    key: int

  DockLayout* = object
    root*: DockNode
    floats*: seq[DockFloat]

  DockEdge = enum
    centerDrop, leftDrop, topDrop, rightDrop, bottomDrop

  WindowEdge = enum
    leftEdge, topEdge, rightEdge, bottomEdge

  WindowFrame* = object
    shown: bool
    expanded: bool
    closed: bool
    frame: Handle
    window: Handle
    scrolls: bool
    scrollBody: ScrollFrame
    plainBody: Handle
    docked: bool
    dockWindow: int
    modal: bool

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

  DropdownState* = object
    open*: bool
    scroll*: Vec2

  DropdownFrame = object
    root: Handle
    list: Handle
    scroll: ScrollFrame
    open: bool
    picked: bool
    kind: string
    selected: pointer
    state: ptr DropdownState

  MenuState* = object
    path: seq[Id]
    origin: Vec2
    titles: seq[Id]
    nextTitles: seq[Id]

  MenuFrame = object
    state: ptr MenuState
    depth: int
    bar: bool
    inBar: bool
    shown: bool
    owner: Handle
    list: Handle

  DockLeaf = object
    gap: bool
    path: seq[int]
    box: Id
    keys: seq[string]
    ids: seq[Id]
    tabs: TabsFrame
    strip: Handle

  DockDrag = object
    active: bool
    released: bool
    key: string
    frame: int
    leaf: int
    group: bool
    window: Id

  DockDrop = object
    found: bool
    insertion: bool
    root: bool
    frame: int
    window: int
    path: seq[int]
    edge: DockEdge
    index: int
    position: Vec2
    size: Vec2

  DockBorder = object
    path: seq[int]
    section: seq[int]

  DockPoint = object
    side: int
    whole: bool

  DockGapChange = object
    found: bool
    removes: bool
    separates: bool
    detaches: bool
    path: seq[int]
    section: seq[int]
    lit: int
    orientation: Orientation
    side: int

  DockSnapKind = enum
    heldSnap, alignSnap, joinSnap

  DockSnap = object
    kind: DockSnapKind
    column: seq[int]
    bar: seq[int]
    center: float32
    before: bool

  DockJoin = object
    top: seq[int]
    columns: seq[seq[int]]
    bars: seq[seq[int]]
    side: int
    orientation: Orientation

  DockGrab = object
    space: Id
    path: seq[int]

  DockPull = object
    space: Id
    grip: Id
    path: seq[int]
    change: DockGapChange
    center: float32
    detached: bool

  DockGrip = object
    handle: Handle
    bar: Id
    node: int
    path: seq[int]
    edge: DockEdge
    orientation: Orientation
    idle: ComputedStyle

  DockFrame = object
    id: Id
    root: Handle
    window: int
    leaves: seq[DockLeaf]
    undocked: seq[string]
    gapChanges: seq[DockGapChange]
    pulled: bool
    joins: seq[DockJoin]
    grips: seq[DockGrip]
    boxes: Table[seq[int], int]
    splitters: Table[seq[int], int]

  DockWindow = object
    id: Id
    node: int
    frame: int
    title: string
    state: WindowState

  DockSpaceFrame = object
    id: Id
    frames: seq[DockFrame]
    windows: seq[DockWindow]
    drag: DockDrag
    ghost: string

  Clipboard* = object
    read*: proc (): string
    write*: proc (text: string)

  SystemDrag* = object
    start*: proc (content: DragContent): bool
    answer*: proc (accepted: bool)

  TextSnapshot = object
    text: string
    caret: int
    anchor: int

  EditGroup = enum
    noGroup, typingGroup, erasingGroup

  PointerMode = enum
    noPointer, charPointer, wordPointer, allPointer, pendingDrag, movingDrag

  TextEdit = object
    caret: int
    anchor: int
    scroll: float32
    goal: float32
    hasGoal: bool
    known: string
    undo: seq[TextSnapshot]
    redo: seq[TextSnapshot]
    group: EditGroup
    typedSpace: bool
    pointer: PointerMode
    word: Slice[int]
    pressStop: int
    drop: int
    keepView: bool

  Area* = object
    position*: Vec2
    size*: Vec2
    content*: Vec2

  Scrub = object
    id: Id
    last: float32
    amount: float64
    moved: bool

  GizmoGrab = object
    id: Id
    manipulator: Id
    center: Vec3
    axes: array[3, Vec3]
    anchor: Vec3
    normal: Vec3
    unit: float32
    side: float32
    octant: Vec3
    angle: float32

  Bounds = object
    parent: Id
    position: Vec2
    size: Vec2
    textPosition: Vec2
    clip: ClipRect
    pieces: seq[CurvePiece]
    reach: float32
    hit: GizmoHit
    content: Vec2
    scroll: Vec2
    scrollable: bool
    scrollPort: Id
    horizontalScroll: bool
    verticalScroll: bool
    floating: bool
    window: bool
    grip: float32
    inert: bool
    space: int

  SliceGrid = object
    columnEdges: array[4, float32]
    rowEdges: array[4, float32]
    columnCoordinates: array[4, float32]
    rowCoordinates: array[4, float32]
    origin: Vec2
    extent: Vec2
    pixels: Vec2
    texture: uint32
    fill: Fill
    tint: Color
    radii: Vec4

  RaisedLayer = tuple[zOrder, position: int]

  OpenLayer = object
    raised: seq[RaisedLayer]
    firstOutline: int
    composited: bool

  Ui* = object
    size: Vec2
    scale: float32
    mouse: Mouse
    hoverId: Id
    cursorId: Id
    activeIds: array[MouseButton, Id]
    pressIds: array[MouseButton, Id]
    releaseIds: array[MouseButton, Id]
    previousBounds: Table[Id, Bounds]
    horizontalScrollTarget: Id
    verticalScrollTarget: Id
    scrollGestureTime: float64
    scrollGestureShift: bool
    scrollFolded: bool
    scrollDeciding: bool
    scrollHeld: Vec2
    scrollPixels: Vec2
    scrollBars: Table[Id, ScrollBarLink]
    previousScrollBars: Table[Id, ScrollBarLink]
    grabOffset: float32
    windowGrab: Vec2
    resizeEdges: set[WindowEdge]
    resizeStart: tuple[position, size: Vec2]
    mouseCursor: MouseCursor
    frontWindow: Id
    currentFrontWindow: Id
    topOrder: int
    currentTopOrder: int
    tabFrames: seq[TabsFrame]
    dockSpaces: seq[DockSpaceFrame]
    dockReleased: Table[string, WindowState]
    dockPresent: Table[Id, HashSet[string]]
    dockPressed: DockGapChange
    dockGrab: DockGrab
    dockPull: DockPull
    dockSnaps: seq[DockSnap]
    dockDragged: bool
    windowRecords: Table[string, WindowState]
    pendingWindows: Table[string, WindowState]
    persistedWindows: Table[string, WindowState]
    persistedLayout: DockLayout
    persistenceLoaded: bool
    dropdownFrames: seq[DropdownFrame]
    menuFrames: seq[MenuFrame]
    keyboard: seq[Event]
    focusId: Id
    focusSeen: bool
    focusVisible: bool
    focusPending: bool
    outlined: seq[int]
    openLayers: seq[OpenLayer]
    screenPointer: Pointer
    outerPointers: seq[OuterPointer]
    spaces: seq[Space]
    previousSpaces: seq[Space]
    nodeSpaces: seq[int]
    revealId: Id
    revealReady: bool
    keyActivated: Id
    focusGroups: seq[FocusGroup]
    focusStops: seq[FocusStop]
    previousFocusStops: seq[FocusStop]
    focusTraps: seq[Id]
    previousFocusTraps: seq[Id]
    focusReturns: seq[FocusReturn]
    cullRecords: Table[Id, CullRecord]
    culledBoxes: seq[CulledBox]
    builtBoxes: seq[CulledBox]
    scrollShift: Vec2
    culledFrames: seq[CulledFrame]
    placeholderInView: bool
    typingIds: HashSet[Id]
    textEdit: TextEdit
    drafts: Table[Id, string]
    chipFocus: HashSet[Id]
    scrub: Scrub
    gizmoGrab: GizmoGrab
    repeatAt: float64
    floatLatch: bool
    clipboard: Clipboard
    clipboardFallback: string
    currentBounds: Table[Id, Bounds]
    previousOrder: seq[Id]
    currentOrder: seq[Id]
    hoverChain: HashSet[Id]
    time: float64
    hoverSince: Table[Id, float64]
    escapeTaken: bool
    pressChains: array[MouseButton, HashSet[Id]]
    dragDrop: DragDrop
    systemDrag: SystemDrag
    indices: Table[Id, int]
    nodes: seq[Node]
    stack: seq[int]
    scopes: seq[Id]
    used: Table[Id, int]
    atlas: Atlas
    theme: Theme
    drawList: DrawList

const
  layerReach = 8192'f32
  colorTexture = 2'u32
  lineSlop = 4'f32
  solidError = 0.25'f32
  translucentError = 0.05'f32
  multiClickInterval = 0.5
  multiClickSlop = 4'f32
  outsideSource = hash("outsideDrag")
  lineScroll = 40'f32
  scrollGestureGap = 0.15
  scrollEdgeSlop = 0.5'f32
  scrollDecision = 8'f32

let emptyShape = TextShape()


proc imageTexture(index: int): uint32 =
  colorTexture + 1 + index.uint32


proc newImpressive*(atlas: Atlas; theme: Theme = nil): Ui =
  for icon in builtinIcons:
    atlas.add(icon)

  Ui(
    atlas: atlas,
    theme: theme,
    mouse: Mouse(position: vec2(-Inf, -Inf)),
    scrollGestureTime: -Inf,
    drawList: DrawList()
  )


proc `theme=`*(ui: var Ui; theme: Theme) =
  ui.theme = theme


proc id*(handle: Handle): Id =
  handle.id


proc hovered*(handle: Handle): bool =
  handle.hovered


proc scroll*(handle: Handle): Vec2 =
  handle.scrollDelta


proc dragDelta*(handle: Handle; button = MouseButton.left): Vec2 =
  if button in handle.heldButtons:
    return handle.pointerMotion


proc pressPoint*(handle: Handle; button = MouseButton.left): Vec2 =
  if button in handle.heldButtons:
    return handle.pressPoints[button]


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


proc focused*(handle: Handle): bool =
  handle.focused


proc selected*(handle: Handle): bool =
  handle.selected


proc activated*(handle: Handle): bool =
  handle.activated


proc submitted*(handle: Handle): bool =
  handle.submitted


proc hoveredLink*(handle: Handle): string =
  handle.hoveredLink


proc clickedLink*(handle: Handle): string =
  handle.clickedLink


proc expanded*(frame: WindowFrame): bool =
  frame.expanded


proc clickCount*(handle: Handle; button = MouseButton.left): int =
  handle.clickCounts[button]


proc mousePosition*(ui: Ui): Vec2 =
  ui.mouse.position


proc mouseCursor*(ui: Ui): MouseCursor =
  ui.mouseCursor


proc `clipboard=`*(ui: var Ui; clipboard: Clipboard) =
  ui.clipboard = clipboard


proc `systemDrag=`*(ui: var Ui; systemDrag: SystemDrag) =
  ui.systemDrag = systemDrag


proc clipboardText*(ui: Ui): string =
  if ui.clipboard.read.isNil:
    return ui.clipboardFallback

  ui.clipboard.read()


proc `clipboardText=`*(ui: var Ui; text: string) =
  ui.clipboardFallback = text

  if not ui.clipboard.write.isNil:
    ui.clipboard.write(text)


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


proc placement*(target: Anchor; pivot: Vec2; pinned = false): Placement =
  Placement(target: target, pivot: pivot, pinned: pinned)


proc at*(point: Vec2; pivot = vec2(0, 0)): Placement =
  Placement(target: Anchor(kind: pointAnchor, offset: point), pivot: pivot)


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


proc drawSliceCell(ui: var Ui; grid: SliceGrid; row, column: int) =
  let corner = vec2(grid.columnEdges[column], grid.rowEdges[row])
  let pieceSize = vec2(grid.columnEdges[column + 1], grid.rowEdges[row + 1]) - corner

  if pieceSize.x <= 0 or pieceSize.y <= 0:
    return

  let uv0 = vec2(grid.columnCoordinates[column], grid.rowCoordinates[row])
  let uv1 = vec2(grid.columnCoordinates[column + 1], grid.rowCoordinates[row + 1])
  let local = corner - grid.origin
  let source = (uv1 - uv0) * grid.pixels * ui.scale
  let tiled = grid.fill == tile and (row == 1 or column == 1) and source.x > 0 and source.y > 0

  if tiled:
    let repeats = vec2(
      if column == 1: pieceSize.x / source.x else: 1,
      if row == 1: pieceSize.y / source.y else: 1
    )
    let tileRegion = vec4(uv0.x, uv0.y, uv1.x - uv0.x, uv1.y - uv0.y)
    ui.drawList.addPiece(
      corner,
      pieceSize,
      vec2(0, 0),
      repeats,
      grid.tint,
      grid.radii,
      grid.texture,
      local,
      grid.extent,
      tileRegion
    )
  else:
    ui.drawList.addPiece(corner, pieceSize, uv0, uv1, grid.tint, grid.radii, grid.texture, local, grid.extent)


proc drawSlices(ui: var Ui; position, size: Vec2; slice: BackgroundImage; tint: Color; radii: Vec4) =
  let index = ui.atlas.imageIndex(slice.image)

  if index < 0:
    return

  let image {.cursor.} = ui.atlas.images[index]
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
  let grid = SliceGrid(
    columnEdges: xs,
    rowEdges: ys,
    columnCoordinates: us,
    rowCoordinates: vs,
    origin: origin,
    extent: extent,
    pixels: pixels,
    texture: imageTexture(index),
    fill: slice.fill,
    tint: tint,
    radii: radii
  )

  for row in 0 .. 2:
    for column in 0 .. 2:
      ui.drawSliceCell(grid, row, column)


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

  let image {.cursor.} = ui.atlas.images[index]
  let pixels = vec2(image.width.float32, image.height.float32)

  if pixels.x <= 0 or pixels.y <= 0 or size.x <= 0 or size.y <= 0:
    return

  if fit == contain:
    let contained = containRect(position, size, pixels)
    ui.drawList.addQuad(
      contained.position * ui.scale,
      contained.size * ui.scale,
      image.orient(vec2(0, 0)),
      image.orient(vec2(1, 1)),
      tint,
      radii,
      imageTexture(index)
    )
    return

  let uvs = coverUvs(size, pixels)
  ui.drawList.addQuad(
    position * ui.scale,
    size * ui.scale,
    image.orient(uvs.low),
    image.orient(uvs.high),
    tint,
    radii,
    imageTexture(index)
  )


proc drawImage(ui: var Ui; position, size: Vec2; style: ComputedStyle; radii: Vec4) =
  let tint = style.backgroundImage.tint.modulate(style.tint)

  if style.fit == fill or style.backgroundImage.slices.isSliced:
    ui.drawSlices(position, size, style.backgroundImage, tint, radii)
    return

  ui.drawFitted(position, size, style.backgroundImage, style.fit, tint, radii)


proc drawGradient(ui: var Ui; position, size: Vec2; gradient: Gradient; radii: Vec4) =
  let colors {.cursor.} = gradient.colors

  if gradient.corners:
    ui.drawList.addCornerGradient(
      position * ui.scale,
      size * ui.scale,
      [colors[0], colors[1], colors[2], colors[3]],
      radii
    )
    return

  let stops = colors.len

  if stops == 0:
    return

  let white = ui.atlas.whiteUv
  let extent = size * ui.scale
  let origin = position * ui.scale
  let axis = if gradient.direction == Direction.row: 0 else: 1
  let segments = max(stops - 1, 1)

  for index in 0 ..< segments:
    let first = colors[index]
    let last = colors[min(index + 1, stops - 1)]
    var start = vec2(0, 0)
    var span = extent
    start[axis] = extent[axis] * index.float32 / segments.float32
    span[axis] = extent[axis] / segments.float32
    let cornerColors =
      if axis == 0: [first, last, last, first]
      else: [first, first, last, last]
    ui.drawList.addShaded(origin + start, span, white, white, cornerColors, radii, atlasTexture, start, extent)


proc outlineRadii(radii: Vec4; spread: float32): Vec4 =
  for index in 0 .. 3:
    result[index] = if radii[index] > 0: radii[index] + spread else: 0


proc drawOutline(ui: var Ui; position, size: Vec2; style: ComputedStyle) =
  if style.outline <= 0 or style.outlineColor.a <= 0:
    return

  let spread = style.outlineOffset + style.outline
  let margin = vec2(spread, spread)
  let white = ui.atlas.whiteUv
  ui.drawList.addBorder(
    (position - margin) * ui.scale,
    (size + margin * 2) * ui.scale,
    white,
    style.outlineColor,
    outlineRadii(style.radiiOf, spread) * ui.scale,
    atlasTexture,
    style.outline * ui.scale
  )


proc drawBoxShadow(ui: var Ui; position, size: Vec2; style: ComputedStyle) =
  if style.boxShadow.color.a <= 0 or size.x <= 0 or size.y <= 0:
    return

  ui.drawList.addBoxShadow(
    position * ui.scale,
    size * ui.scale,
    style.boxShadow.offset * ui.scale,
    style.boxShadow.blur * ui.scale,
    style.boxShadow.color,
    style.radiiOf * ui.scale
  )


proc drawInnerBoxShadow(ui: var Ui; position, size: Vec2; style: ComputedStyle) =
  let border = vec2(style.border, style.border)
  let inside = size - border * 2

  if style.innerBoxShadow.color.a <= 0 or inside.x <= 0 or inside.y <= 0:
    return

  ui.drawList.addInnerBoxShadow(
    (position + border) * ui.scale,
    inside * ui.scale,
    style.innerBoxShadow.offset * ui.scale,
    style.innerBoxShadow.blur * ui.scale,
    style.innerBoxShadow.color,
    max(style.radiiOf - style.border, vec4(0, 0, 0, 0)) * ui.scale
  )


proc isEmpty(sides: Sides): bool =
  sides == Sides()


proc feathering(ui: Ui; position, size: Vec2; radii: Vec4; sides: Sides): Feather =
  if sides.isEmpty:
    return

  let widths = vec4(sides.top, sides.right, sides.bottom, sides.left)
  let area = ClipRect(position: position * ui.scale, size: size * ui.scale)
  feathered(area, radii * ui.scale, widths * ui.scale)


proc drawBox(ui: var Ui; position, size: Vec2; style: ComputedStyle) =
  let white = ui.atlas.whiteUv
  let radii = style.radiiOf
  ui.drawList.feather = ui.feathering(position, size, radii, style.feather)
  ui.drawBoxShadow(position, size, style)

  if style.backgroundSet or style.background.a > 0:
    ui.drawList.addQuad(
      position * ui.scale,
      size * ui.scale,
      white,
      white,
      style.background,
      radii * ui.scale,
      atlasTexture
    )

  ui.drawImage(position, size, style, radii * ui.scale)
  ui.drawGradient(position, size, style.gradient, radii * ui.scale)
  ui.drawInnerBoxShadow(position, size, style)

  if style.border > 0:
    ui.drawList.addBorder(
      position * ui.scale,
      size * ui.scale,
      white,
      style.borderColor,
      radii * ui.scale,
      atlasTexture,
      style.border * ui.scale,
      style.borderDash.length * ui.scale,
      style.borderDash.spacing * ui.scale,
      style.borderDash.roundness
    )

  ui.drawList.feather = Feather()


proc shape(ui: Ui; text: string; style: ComputedStyle): TextShape =
  if text.len == 0 or not ui.atlas.hasFonts:
    return emptyShape

  ui.atlas.shape(style.font, text, style.fontSize, style.language)


proc drawGlyph(ui: var Ui; pen: Vec2; glyph: Glyph; style: ComputedStyle) =
  if glyph.size.x <= 0 or glyph.size.y <= 0:
    return

  var origin = pen + glyph.offset

  if glyph.exact:
    origin = origin.snapped(1)

  let texture = if glyph.color: colorTexture else: atlasTexture
  let page = if glyph.color: ui.atlas.color else: ui.atlas.alpha
  let uv0 = glyph.atlasOrigin / page.size.float32
  let uv1 = (glyph.atlasOrigin + glyph.atlasSize) / page.size.float32
  let tint = if glyph.color: color(1, 1, 1, style.textColor.a) else: style.textColor
  ui.drawList.addGlyph(origin, glyph.size, uv0, uv1, tint, texture)


proc drawGlyphs(ui: var Ui; pen: var Vec2; glyphs: openArray[ShapedGlyph]; style: ComputedStyle) =
  for index, shaped in glyphs:
    if index > 0:
      pen.x += shaped.kerning

    ui.drawGlyph(pen, shaped.glyph, style)
    pen.x += shaped.glyph.advance


proc spanIndex(spans: seq[TextSpan]; offset: int): int =
  spans.lowerBound(offset, proc (span: TextSpan; key: int): int = cmp(span.last, key + 1))


proc inside(spans: seq[TextSpan]; index, offset: int): bool =
  index < spans.len and spans[index].first <= offset


proc boundary(spans: seq[TextSpan]; index, offset: int): int =
  if index >= spans.len:
    return high(int)

  if spans.inside(index, offset):
    return spans[index].last

  spans[index].first


proc runStop(shape: TextShape; start, stop, boundary: int): int =
  result = start

  while result < stop and shape.offsets[result] < boundary:
    inc result


proc kerningAt(shape: TextShape; index, lineFirst: int): float32 =
  if index > lineFirst:
    return shape.glyphs[index].kerning


proc runWidth(shape: TextShape; first, last, lineFirst: int): float32 =
  for index in first ..< last:
    result += shape.kerningAt(index, lineFirst) + shape.glyphs[index].glyph.advance


proc drawRun(ui: var Ui; pen: var Vec2; shape: TextShape; first, last, lineFirst: int; style: ComputedStyle) =
  for index in first ..< last:
    pen.x += shape.kerningAt(index, lineFirst)
    ui.drawGlyph(pen, shape.glyphs[index].glyph, style)
    pen.x += shape.glyphs[index].glyph.advance


proc drawUnderline(ui: var Ui; x, width, baseline: float32; line: TextLine; style: ComputedStyle) =
  if style.underline <= 0 or width <= 0:
    return

  let white = ui.atlas.whiteUv
  let gap = max(-line.descent * 0.35, 1) * ui.scale
  let thickness = max(style.underline * ui.scale, 1)
  ui.drawList.addQuad(
    vec2(x, round(baseline + gap)),
    vec2(width, thickness),
    white,
    white,
    style.textColor,
    vec4(0, 0, 0, 0),
    atlasTexture
  )


proc drawSpanBox(ui: var Ui; position, size: Vec2; style: ComputedStyle) =
  let white = ui.atlas.whiteUv

  if style.background.a > 0:
    ui.drawList.addQuad(
      position * ui.scale,
      size * ui.scale,
      white,
      white,
      style.background,
      style.radiiOf * ui.scale,
      atlasTexture
    )

  ui.drawOutline(position, size, style)


proc drawSegment(ui: var Ui; pen: var Vec2; top: float32; node: Node; line: TextLine; start: int): int =
  let offset = node.shape.offsets[start]
  let index = node.spans.spanIndex(offset)
  let spanned = node.spans.inside(index, offset)
  let stop = node.shape.runStop(start, line.last, node.spans.boundary(index, offset))
  let style {.cursor.} = if spanned: node.spans[index].style else: node.style
  let width = node.shape.runWidth(start, stop, line.first)
  let left = pen.x

  if spanned:
    ui.drawSpanBox(vec2(left / ui.scale, top), vec2(width / ui.scale, line.ascent - line.descent), style)

  ui.drawRun(pen, node.shape, start, stop, line.first, style)
  ui.drawUnderline(left, width, pen.y, line, style)
  stop


proc drawTextLine(ui: var Ui; position: Vec2; node: Node; line: TextLine) =
  let top = position.y + line.textTop
  let left = position.x + node.style.textAlign.lineStart(node.alignedWidth, line.width)
  var pen = vec2(left, top + line.ascent).snapped(ui.scale) * ui.scale
  var index = line.first

  while index < line.last:
    index = ui.drawSegment(pen, top, node, line, index)

  if line.ellipsis:
    ui.drawGlyphs(pen, node.shape.ellipsisGlyphs, node.style)


proc drawText(ui: var Ui; position: Vec2; node: Node) =
  if not ui.atlas.hasFonts:
    return

  for line in node.lines:
    ui.drawTextLine(position, node, line)


proc contains(position, size, point: Vec2): bool =
  point.x >= position.x and point.y >= position.y and
    point.x < position.x + size.x and point.y < position.y + size.y


proc contains(bounds: Bounds; point: Vec2): bool =
  if not contains(bounds.clip.position, bounds.clip.size, point):
    return false

  if bounds.hit != nil:
    return bounds.hit.contains(point)

  if bounds.pieces.len > 0:
    return bounds.pieces.distance(point) <= bounds.reach

  contains(bounds.position, bounds.size, point)


proc contains(bounds: Bounds; points: seq[SpacePoint]): bool =
  let located = points[bounds.space]
  located.found and bounds.contains(located.point)


proc scaled(clip: ClipRect; scale: float32): ClipRect =
  ClipRect(position: clip.position * scale, size: clip.size * scale)


proc paddingBox(node: Node): ClipRect =
  let border = vec2(node.style.border, node.style.border)
  ClipRect(position: node.position + border, size: max(node.size - border * 2, vec2(0, 0)))


proc locate(ui: Ui; space: int; point: Vec2): SpacePoint =
  if space == 0:
    return SpacePoint(found: true, point: point)

  if point.x == -Inf or not ui.previousSpaces[space].invertible:
    return

  let projected = ui.previousSpaces[space].inverse.project(point)
  SpacePoint(found: projected.visible, point: projected.point)


proc reaches(ui: Ui; space: int; point: Vec2): bool =
  var current = space

  while current != 0:
    let bounds = ui.previousSpaces[current].bounds
    current = ui.previousSpaces[current].parent
    let outer = ui.locate(current, point)

    if not outer.found or not contains(bounds.position, bounds.size, outer.point):
      return false

  true


proc locateAll(ui: Ui; point: Vec2): seq[SpacePoint] =
  for space in 0 ..< max(ui.previousSpaces.len, 1):
    var located = ui.locate(space, point)
    located.found = located.found and ui.reaches(space, point)
    result.add located


proc pointer(mouse: Mouse): Pointer =
  result.position = mouse.position
  result.motion = mouse.motion

  for button, state in mouse.buttons:
    result.presses[button] = state.pressPosition


proc usePointer(ui: var Ui; pointer: Pointer) =
  ui.mouse.position = pointer.position
  ui.mouse.motion = pointer.motion

  for button, state in ui.mouse.buttons.mpairs:
    state.pressPosition = pointer.presses[button]


proc pointerIn(ui: Ui; space: int): Pointer =
  let screen = ui.screenPointer
  let position = ui.locate(space, screen.position)

  if not position.found:
    return screen

  result.position = position.point
  let start = ui.locate(space, screen.position - screen.motion)

  if start.found:
    result.motion = position.point - start.point

  for button, press in screen.presses:
    result.presses[button] = ui.locate(space, press).point


proc enterSpace(ui: var Ui; node: int) =
  let id = ui.nodes[node].id

  if id notin ui.previousBounds:
    return

  ui.outerPointers.add OuterPointer(node: node, pointer: ui.mouse.pointer)
  ui.usePointer(ui.pointerIn(ui.previousBounds[id].space))


proc leaveSpace(ui: var Ui; node: int) =
  if ui.outerPointers.len > 0 and ui.outerPointers[^1].node == node:
    ui.usePointer(ui.outerPointers.pop().pointer)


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


proc scrolledId(ui: Ui): Id =
  let bounds = ui.previousBounds.getOrDefault(ui.hoverId)
  if bounds.hit != nil: bounds.parent else: ui.hoverId


proc interact(ui: var Ui; id: Id; disabled: bool): Handle =
  result.id = id

  if disabled:
    return

  if id == ui.keyActivated:
    result.clickedButtons.incl MouseButton.left

  result.hovered = id in ui.hoverChain
  result.dragged = id != 0 and ui.dragDrop.source == id
  result.dropTarget = id != 0 and ui.dragDrop.target == id

  if result.hovered and ui.scrolledId == id:
    result.scrollDelta = ui.mouse.scroll

  for button, state in ui.mouse.buttons:
    let held = ui.activeIds[button] == id and state.down
    let released = state.released and ui.releaseIds[button] == id

    if held:
      result.heldButtons.incl button
      result.pointerMotion = ui.mouse.motion
      result.pressPoints[button] = state.pressPosition

    if held and result.hovered:
      result.pressedButtons.incl button

    if held:
      result.clickCounts[button] = state.clicks

    if state.pressed and ui.pressIds[button] == id:
      result.downButtons.incl button

    if released:
      result.upButtons.incl button

    if released and ui.activeIds[button] == id:
      result.clickedButtons.incl button


proc stateStyle(
  ui: var Ui;
  handle: var Handle;
  class, parentClasses: openArray[Class];
  style: openArray[Property];
  inherited: bool;
  parentStates: set[PropertyKind];
  ancestors: openArray[Ancestor]
): ComputedStyle =
  result = compute(
    ui.theme,
    class,
    parentClasses,
    style,
    handle.hovered,
    handle.held(left),
    inherited,
    parentStates,
    handle.checked,
    handle.front,
    handle.focused,
    handle.selected,
    handle.dragged,
    handle.dropTarget,
    ancestors
  )

  if inherited:
    result.disabled = true
    return

  if not result.disabled:
    return

  handle = Handle(id: handle.id, checked: handle.checked, front: handle.front, selected: handle.selected)
  result = compute(
    ui.theme,
    class,
    parentClasses,
    style,
    disabled = true,
    parentStates = parentStates,
    checked = handle.checked,
    front = handle.front,
    selected = handle.selected,
    ancestors = ancestors
  )


proc computeStyle(
  ui: var Ui;
  handle: var Handle;
  class, parentClasses: openArray[Class];
  style: openArray[Property];
  parentStates: set[PropertyKind];
  ancestors: openArray[Ancestor] = []
): ComputedStyle =
  let parent {.cursor.} = ui.nodes[ui.stack[^1]].style
  result = ui.stateStyle(handle, class, parentClasses, style, parent.disabled, parentStates, ancestors)

  if result.language.len == 0:
    result.language = parent.language


proc ancestorsOf(ui: Ui; parent: int; class: openArray[Class]): seq[Ancestor] =
  if not ui.theme.hasNestedRules(class):
    return

  var index = parent

  while index > 0 and ui.nodes[index].kind != floatingNode:
    index = ui.nodes[index].parent
    result.add Ancestor(classes: ui.nodes[index].classes, states: ui.nodes[index].states)


proc computeChildStyle(
  ui: var Ui;
  handle: var Handle;
  class: openArray[Class];
  style: openArray[Property]
): ComputedStyle =
  let parent = ui.stack[^1]
  let ancestors = ui.ancestorsOf(parent, class)
  ui.computeStyle(handle, class, ui.nodes[parent].classes, style, ui.nodes[parent].states, ancestors)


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

  if handle.selected:
    result.incl PropertyKind.selected

  if handle.focused:
    result.incl PropertyKind.focus

  if handle.dragged:
    result.incl PropertyKind.dragged

  if handle.dropTarget:
    result.incl PropertyKind.dropTarget


proc enclosingTrap(ui: Ui): Id =
  for index in countdown(ui.stack.high, 0):
    let node {.cursor.} = ui.nodes[ui.stack[index]]

    if node.style.trapFocus:
      return node.id


proc takeFocus(ui: var Ui; id: Id) =
  if ui.focusId == id:
    return

  ui.focusId = id
  ui.textEdit = TextEdit()


proc currentGroup(ui: Ui): FocusGroup =
  if ui.focusGroups.len > 0:
    return ui.focusGroups[^1]


proc pressedFocus(ui: Ui; id: Id): bool =
  ui.mouse.buttons[MouseButton.left].pressed and id in ui.pressChains[MouseButton.left]


proc registerFocus(ui: var Ui; handle: Handle; style: ComputedStyle) =
  if not style.focusable or style.disabled:
    return

  if ui.focusPending or ui.pressedFocus(handle.id):
    ui.focusPending = false
    ui.takeFocus(handle.id)

  if ui.focusId == handle.id:
    ui.focusSeen = true

  ui.focusStops.add FocusStop(
    id: handle.id,
    trap: ui.enclosingTrap,
    group: ui.currentGroup,
    checked: handle.checked or handle.selected,
    typing: handle.id in ui.typingIds
  )


proc registerTrap(ui: var Ui; id: Id; style: ComputedStyle) =
  if not style.trapFocus:
    return

  ui.focusTraps.add id

  if id notin ui.previousFocusTraps:
    ui.focusReturns.add FocusReturn(trap: id, target: ui.focusId)


proc ownsFocus(ui: Ui; id: Id): bool =
  id == ui.focusId and id notin ui.typingIds


proc openBox(
  ui: var Ui;
  id: Id;
  text: string;
  class: openArray[Class];
  style: openArray[Property];
  checked: bool;
  front = false;
  focused = false;
  selected = false
): Handle =
  let parent = ui.stack[^1]
  result = ui.interact(id, ui.nodes[parent].style.disabled)
  result.checked = checked
  result.front = front
  result.selected = selected
  result.focused = focused or ui.ownsFocus(id) and ui.focusVisible
  let computed = ui.computeChildStyle(result, class, style)
  var node = newNode(id, parent, text, class, ui.shape(text, computed), computed)
  node.states = result.statesOf(computed)
  ui.registerFocus(result, computed)
  ui.registerTrap(id, computed)
  result.focused = (focused or ui.ownsFocus(id)) and not computed.disabled
  result.node = ui.nodes.append node
  ui.stack.add result.node
  ui.scopes.add id


proc boxAt*(
  ui: var Ui;
  site: Id;
  text: string;
  class: openArray[Class];
  style: openArray[Property];
  checked = false
): Handle {.discardable.} =
  ui.openBox(ui.scopedId(site), text, class, style, checked)


proc flowLayerAt*(
  ui: var Ui;
  site: Id;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  result = ui.boxAt(site, "", class, style)
  ui.nodes[result.node].layer = true
  ui.enterSpace(result.node)


proc base*(ui: var Ui; style: openArray[Property]) =
  ui.nodes[0].style.apply(style)


proc peekAt(ui: var Ui; id: Id; class: openArray[Class]; style: openArray[Property]; checked: bool): Handle =
  let parent = ui.stack[^1]
  result = ui.interact(id, ui.nodes[parent].style.disabled)
  result.checked = checked
  discard ui.computeChildStyle(result, class, style)


proc clickedAt(ui: var Ui; id: Id; class: openArray[Class]; style: openArray[Property]; checked: bool): bool =
  ui.peekAt(id, class, style, checked).clicked


proc closeBox*(ui: var Ui; handle: Handle): Handle {.discardable.} =
  ui.leaveSpace(ui.stack[^1])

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


proc focus*(ui: var Ui; handle: Handle) =
  ui.takeFocus(handle.id)
  ui.revealId = handle.id
  ui.focusSeen = true


proc focusNext*(ui: var Ui) =
  ui.focusPending = true


proc blur*(ui: var Ui) =
  ui.takeFocus(0)


proc openFocusGroup*(ui: var Ui; key: Hash; axes: set[Orientation]; follow: bool) =
  ui.focusGroups.add FocusGroup(id: hash((ui.scopes[^1], key)), axes: axes, follow: follow)


proc closeFocusGroup*(ui: var Ui) =
  if ui.focusGroups.len > 0:
    ui.focusGroups.setLen(ui.focusGroups.len - 1)


template focusGroup*(ui: var Ui; key: typed; axes: set[Orientation]; follow: bool; body: untyped) =
  ui.openFocusGroup(hash(key), axes, follow)
  body
  ui.closeFocusGroup()


template focusGroup*(ui: var Ui; key: typed; body: untyped) =
  ui.focusGroup(key, {horizontal, vertical}, false, body)


template keyed*(ui: var Ui; key: typed; body: untyped) =
  ui.pushScope(hash(key))
  body
  ui.popScope()


proc lineAt*(
  ui: var Ui;
  site: Id;
  knots: openArray[Knot];
  class: openArray[Class];
  style: openArray[Property];
  checked = false
): Handle {.discardable.} =
  let id = ui.scopedId(site)
  let parent = ui.stack[^1]
  result = ui.interact(id, ui.nodes[parent].style.disabled)
  result.checked = checked
  let computed = ui.computeChildStyle(result, class, style)
  var node = newNode(id, parent, "", class, emptyShape, computed)
  node.states = result.statesOf(computed)
  node.kind = lineNode
  node.knots = @knots
  result.node = ui.nodes.append node


proc gizmosAt*(ui: var Ui; scene: GizmoScene): int {.discardable.} =
  result = ui.stack[^1]
  let id = ui.scopedId(hash("gizmos"))
  var node = newNode(id, result, "", [], emptyShape, ui.nodes[result].style)
  node.kind = gizmoNode
  node.gizmos = scene
  discard ui.nodes.append node


proc gripAt*(ui: var Ui; scene: GizmoScene; parent: int; site: Id): Handle =
  let id = ui.scopedId(hash((ui.nodes[parent].id, site)))
  result = ui.interact(id, ui.nodes[parent].style.disabled)
  var node = newNode(id, parent, "", [], emptyShape, ComputedStyle(cursor: some(pointerCursor)))
  node.kind = gripNode
  node.style.disabled = ui.nodes[parent].style.disabled
  result.node = ui.nodes.append node
  scene.grips.add id


proc anchorId(ui: Ui; anchor: Anchor; parent: int): Id =
  if anchor.kind == parentAnchor:
    return ui.nodes[parent].id

  anchor.target


proc openFloating(ui: var Ui; handle: Handle; class: openArray[Class]; computed: ComputedStyle): int =
  var node = newNode(handle.id, ui.stack[^1], "", class, emptyShape, computed)
  node.states = handle.statesOf(computed)
  node.style.resolveOnScreen(ui.size)
  node.kind = floatingNode
  node.layer = true
  ui.registerTrap(handle.id, computed)
  result = ui.nodes.append node
  ui.stack.add result
  ui.scopes.add handle.id
  ui.enterSpace(result)


proc layerAt*(
  ui: var Ui;
  site: Id;
  placement: Placement;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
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


template layer*(
  ui: var Ui;
  placement: Placement;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let handle = ui.layerAt(id, placement, class, style)
  body
  ui.closeBox(handle)


template layer*(ui: var Ui; class: openArray[Class]; style: openArray[Property]; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let handle = ui.flowLayerAt(id, class, style)
  body
  ui.closeBox(handle)


template layer*(ui: var Ui; body: untyped): Handle =
  ui.layer([], [], body)


template layer*(ui: var Ui; class: openArray[Class]; body: untyped): Handle =
  ui.layer(class, [], body)


template layer*(ui: var Ui; style: openArray[Property]; body: untyped): Handle =
  ui.layer([], style, body)


template layer*(ui: var Ui; placement: Placement; body: untyped): Handle =
  ui.layer(placement, [], [], body)


template layer*(ui: var Ui; placement: Placement; class: openArray[Class]; body: untyped): Handle =
  ui.layer(placement, class, [], body)


template layer*(ui: var Ui; placement: Placement; style: openArray[Property]; body: untyped): Handle =
  ui.layer(placement, [], style, body)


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


proc inGrip(bounds: Bounds; point: Vec2): bool =
  let inset = vec2(bounds.grip, bounds.grip)
  let inner = contains(bounds.position + inset, bounds.size - inset * 2, point)
  bounds.grip > 0 and contains(bounds.position, bounds.size, point) and not inner


proc gripOwner(ui: Ui; id: Id; point: Vec2): Id =
  var current = id

  while current != 0 and current in ui.previousBounds:
    let bounds = ui.previousBounds[current]

    if bounds.window and bounds.inGrip(ui.locate(bounds.space, point).point):
      return current

    if bounds.floating:
      return id

    current = bounds.parent

  id


proc hitAt(ui: Ui; point: Vec2; inert = false): Id =
  let points = ui.locateAll(point)

  for index in countdown(ui.previousOrder.high, 0):
    let id = ui.previousOrder[index]

    if (inert or not ui.previousBounds[id].inert) and ui.previousBounds[id].contains(points):
      return id


proc topmost(ui: Ui; point: Vec2): Id =
  ui.gripOwner(ui.hitAt(point), point)


proc chain(ui: Ui; id: Id): HashSet[Id] =
  var current = id

  while current != 0 and current in ui.previousBounds:
    result.incl current
    current = ui.previousBounds[current].parent


proc scrolls(bounds: Bounds; axis: int): bool =
  if axis == 0:
    return bounds.horizontalScroll

  bounds.verticalScroll


proc canScroll(bounds: Bounds; axis: int; change: float32): bool =
  let range = max(bounds.content[axis] - bounds.size[axis], 0)

  if not bounds.scrolls(axis) or range <= scrollEdgeSlop:
    return false

  if change < 0:
    return bounds.scroll[axis] > scrollEdgeSlop

  if change > 0:
    return bounds.scroll[axis] < range - scrollEdgeSlop

  true


proc canScroll(ui: Ui; id: Id; axis: int; change: float32): bool =
  id in ui.previousBounds and ui.previousBounds[id].canScroll(axis, change)


proc scrollTargetOf(ui: Ui; id: Id; axis: int; change: float32): Id =
  var current = id

  while current != 0 and current in ui.previousBounds:
    let bounds = ui.previousBounds[current]

    if bounds.canScroll(axis, change):
      return current

    if ui.canScroll(bounds.scrollPort, axis, change):
      return bounds.scrollPort

    current = bounds.parent


proc hoveredScrollBar(ui: Ui): Id =
  var current = ui.hoverId

  while current != 0 and current in ui.previousBounds:
    if current in ui.previousScrollBars:
      return current

    current = ui.previousBounds[current].parent


proc startBarGesture(ui: var Ui; bar: Id) =
  let link = ui.previousScrollBars[bar]
  var targets: array[Orientation, Id]
  targets[link.axis] = link.port
  ui.horizontalScrollTarget = targets[horizontal]
  ui.verticalScrollTarget = targets[vertical]
  ui.scrollFolded = true


proc startAxisGesture(ui: var Ui) =
  let change = -ui.scrollPixels
  let strong = if abs(change.y) >= abs(change.x): 1 else: 0
  let weak = 1 - strong
  var targets: array[2, Id]
  targets[strong] = ui.scrollTargetOf(ui.hoverId, strong, change[strong])

  if targets[strong] != 0 and ui.canScroll(targets[strong], weak, change[weak]):
    targets[weak] = targets[strong]

  ui.horizontalScrollTarget = targets[0]
  ui.verticalScrollTarget = targets[1]


proc beginScrollGesture(ui: var Ui) =
  let bar = ui.hoveredScrollBar
  ui.horizontalScrollTarget = 0
  ui.verticalScrollTarget = 0
  ui.scrollHeld = vec2(0, 0)
  ui.scrollFolded = false
  ui.scrollDeciding = bar == 0

  if bar != 0:
    ui.startBarGesture(bar)


proc decideScrollGesture(ui: var Ui) =
  ui.scrollHeld += ui.scrollPixels
  ui.scrollPixels = vec2(0, 0)

  if max(abs(ui.scrollHeld.x), abs(ui.scrollHeld.y)) < scrollDecision:
    return

  ui.scrollDeciding = false
  ui.scrollPixels = ui.scrollHeld
  ui.startAxisGesture()


proc dominant(delta: Vec2): float32 =
  if abs(delta.x) > abs(delta.y):
    return delta.x

  delta.y


proc wheelDelta(ui: Ui; target: Id): Vec2 =
  var pixels = ui.scrollPixels

  if ui.scrollFolded:
    pixels = vec2(pixels.dominant, pixels.dominant)

  let horizontal = if ui.horizontalScrollTarget == target: pixels.x else: 0
  let vertical = if ui.verticalScrollTarget == target: pixels.y else: 0
  vec2(horizontal, vertical)


proc linkScrollBar(ui: var Ui; bar: Handle; port: Id; axis: Orientation) =
  ui.scrollBars[bar.id] = ScrollBarLink(port: port, axis: axis)


proc routeScroll(ui: var Ui) =
  ui.scrollPixels = ui.mouse.scrollPixels

  if ui.scrollPixels == vec2(0, 0):
    return

  let paused = ui.time - ui.scrollGestureTime > scrollGestureGap
  let turned = ui.mouse.shift != ui.scrollGestureShift

  if paused or turned:
    ui.beginScrollGesture()

  ui.scrollGestureTime = ui.time
  ui.scrollGestureShift = ui.mouse.shift

  if ui.scrollDeciding:
    ui.decideScrollGesture()


proc hitTest(ui: var Ui) =
  ui.hoverId = ui.topmost(ui.mouse.position)
  ui.hoverChain = ui.chain(ui.hoverId)
  ui.routeScroll()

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


proc resetHoverTimes(ui: var Ui) =
  for since in ui.hoverSince.mvalues:
    since = Inf


proc trackHover(ui: var Ui) =
  let covering = ui.hitAt(ui.mouse.position, inert = true)
  let chain = ui.chain(covering)
  ui.cursorId = ui.gripOwner(covering, ui.mouse.position)
  var gone: seq[Id]

  for id in ui.hoverSince.keys:
    if id notin chain:
      gone.add id

  for id in gone:
    ui.hoverSince.del id

  for id in chain:
    if id notin ui.hoverSince:
      ui.hoverSince[id] = ui.time

  for state in ui.mouse.buttons:
    if state.pressed:
      ui.resetHoverTimes()


proc blurOutside(ui: var Ui) =
  for button, state in ui.mouse.buttons:
    if state.pressed and ui.focusId notin ui.pressChains[button]:
      ui.focusId = 0


proc hideFocusOnPress(ui: var Ui) =
  for state in ui.mouse.buttons:
    if state.pressed:
      ui.focusVisible = false


proc findStop(stops: seq[FocusStop]; id: Id): int =
  result = -1

  for index, stop in stops:
    if stop.id == id and id != 0:
      return index


proc groupKey(stop: FocusStop): Id =
  if stop.group.id != 0:
    return stop.group.id

  stop.id


proc memberRank(ui: Ui; stop: FocusStop): int =
  if stop.id == ui.focusId:
    return 2

  if stop.checked:
    return 1


proc groupTarget(ui: Ui; stops: seq[FocusStop]; trap, group: Id): Id =
  var best = -1

  for stop in stops:
    let rank = ui.memberRank(stop)

    if stop.trap == trap and stop.group.id == group and rank > best:
      best = rank
      result = stop.id


proc tabEntries(ui: Ui; stops: seq[FocusStop]; trap: Id): seq[FocusStop] =
  var seen: HashSet[Id]

  for stop in stops:
    if stop.trap == trap and stop.groupKey notin seen:
      seen.incl stop.groupKey
      var entry = stop
      entry.id = if stop.group.id != 0: ui.groupTarget(stops, trap, stop.group.id) else: stop.id
      result.add entry


proc activeTrap(ui: Ui): Id =
  if ui.previousFocusTraps.len > 0:
    return ui.previousFocusTraps[^1]


proc focusedKey(ui: Ui; stops: seq[FocusStop]): Id =
  let index = stops.findStop(ui.focusId)

  if index >= 0:
    return stops[index].groupKey


proc wrapped(index, step, count: int): int =
  (index + step + count) mod count


proc moveTab(ui: var Ui; backward: bool) =
  let entries = ui.tabEntries(ui.previousFocusStops, ui.activeTrap)

  if entries.len == 0:
    return

  let key = ui.focusedKey(ui.previousFocusStops)
  let step = if backward: -1 else: 1
  var index = -1

  for position, entry in entries:
    if key != 0 and entry.groupKey == key:
      index = position

  let first = if backward: entries.high else: 0
  let next = if index < 0: first else: wrapped(index, step, entries.len)
  ui.takeFocus(entries[next].id)
  ui.revealId = entries[next].id
  ui.focusVisible = true


proc groupMembers(stops: seq[FocusStop]; current: FocusStop): seq[Id] =
  for stop in stops:
    if stop.trap == current.trap and stop.group.id == current.group.id:
      result.add stop.id


proc moveInGroup(ui: var Ui; axis: Orientation; step: int) =
  let index = ui.previousFocusStops.findStop(ui.focusId)

  if index < 0:
    return

  let current = ui.previousFocusStops[index]

  if current.typing or current.group.id == 0 or axis notin current.group.axes:
    return

  let members = ui.previousFocusStops.groupMembers(current)
  let target = members[wrapped(members.find(current.id), step, members.len)]
  ui.takeFocus(target)
  ui.revealId = target
  ui.focusVisible = true

  if current.group.follow:
    ui.keyActivated = target


proc arrow(ui: var Ui; axis: Orientation; step: int) =
  if ui.activeTrap != 0 and ui.previousFocusStops.findStop(ui.focusId) < 0:
    ui.moveTab(step < 0)
    return

  ui.moveInGroup(axis, step)


proc activateFocus(ui: var Ui) =
  let index = ui.previousFocusStops.findStop(ui.focusId)

  if index < 0 or ui.previousFocusStops[index].typing:
    return

  ui.keyActivated = ui.focusId
  ui.focusVisible = true


proc navigate(ui: var Ui; event: Event) =
  if event.kind != keyDown or event.modifiers * {control, alt, super} != {}:
    return

  case event.key
  of tabKey: ui.moveTab(shift in event.modifiers)
  of enterKey, spaceKey: ui.activateFocus()
  of leftKey: ui.arrow(horizontal, -1)
  of rightKey: ui.arrow(horizontal, 1)
  of upKey: ui.arrow(vertical, -1)
  of downKey: ui.arrow(vertical, 1)
  else: discard


proc navigateFocus(ui: var Ui) =
  ui.keyActivated = 0
  ui.hideFocusOnPress()

  for event in ui.keyboard:
    ui.navigate(event)

  ui.typingIds.clear()
  ui.revealReady = ui.revealId != 0 and ui.revealId in ui.previousBounds


proc beginInput(mouse: var Mouse) =
  mouse.motion = vec2(0, 0)
  mouse.scroll = vec2(0, 0)
  mouse.scrollPixels = vec2(0, 0)

  for state in mouse.buttons.mitems:
    state.pressed = false
    state.released = false


proc countClick(state: var ButtonState; position: Vec2; time: float64) =
  let quick = time > 0 and time - state.pressTime <= multiClickInterval
  let near = (position - state.pressPosition).length <= multiClickSlop
  state.clicks = if quick and near: state.clicks + 1 else: 1
  state.pressTime = time


proc pixelDelta(event: Event): Vec2 =
  if event.pixels != vec2(0, 0):
    return event.pixels

  event.delta * lineScroll


proc turnedByShift(delta: Vec2; modifiers: set[Modifier]): Vec2 =
  if shift notin modifiers:
    return delta

  vec2(delta.dominant, 0)


proc apply(mouse: var Mouse; event: Event) =
  if event.kind in {mouseMove, mouseDown, mouseUp, mouseScroll, keyDown}:
    mouse.shift = shift in event.modifiers
    mouse.modifiers = event.modifiers

  case event.kind
  of mouseMove:
    if mouse.position.x > -Inf:
      mouse.motion += event.position - mouse.position

    mouse.position = event.position
  of mouseDown:
    mouse.buttons[event.button].countClick(mouse.position, event.time)
    mouse.buttons[event.button].down = true
    mouse.buttons[event.button].pressed = true
    mouse.buttons[event.button].pressPosition = mouse.position
    mouse.buttons[event.button].pressModifiers = event.modifiers
  of mouseUp:
    mouse.buttons[event.button].down = false
    mouse.buttons[event.button].released = true
  of mouseScroll:
    mouse.scroll += event.delta.turnedByShift(event.modifiers)
    mouse.scrollPixels += event.pixelDelta.turnedByShift(event.modifiers)
  of dragMove, dragRelease:
    mouse.position = event.place
  of dragLeave:
    mouse.position = vec2(-Inf, -Inf)
  of keyDown, character:
    discard


proc collectDrag(ui: var Ui; event: Event) =
  case event.kind
  of dragMove, dragRelease:
    ui.dragDrop.outside = ContentDrag(content: event.content.withLink)
    ui.dragDrop.dropped = event.kind == dragRelease
  of dragLeave:
    ui.dragDrop.outside = nil
  else:
    discard


proc collectKeyboard(ui: var Ui; event: Event) =
  if event.kind in {keyDown, character}:
    ui.keyboard.add event


proc takeEscape(ui: var Ui): bool =
  if ui.escapeTaken:
    return false

  for event in ui.keyboard:
    if event.kind == keyDown and event.key == escapeKey:
      ui.escapeTaken = true
      return true


proc endDrag(ui: var Ui) =
  ui.dragDrop.source = 0
  ui.dragDrop.payload = nil
  ui.dragDrop.outgoing = DragContent()
  ui.dragDrop.target = 0
  ui.dragDrop.released = false


proc dropTargetUnder(ui: Ui): Id =
  var current = ui.hoverId

  while current != 0 and current notin ui.dragDrop.targets and current in ui.previousBounds:
    current = ui.previousBounds[current].parent

  if current in ui.dragDrop.targets:
    return current


proc settleDropTargets(ui: var Ui) =
  ui.dragDrop.targets.clear()

  for candidate in ui.dragDrop.previousCandidates:
    if candidate.accepts(ui.dragDrop.payload):
      ui.dragDrop.targets.incl candidate.id


proc findTarget(ui: var Ui) =
  ui.settleDropTargets()
  ui.dragDrop.target = ui.dropTargetUnder()


proc trackOutsideDrag(ui: var Ui) =
  ui.dragDrop.source = outsideSource
  ui.dragDrop.payload = ui.dragDrop.outside
  ui.dragDrop.released = ui.dragDrop.dropped
  ui.findTarget()

  if ui.dragDrop.dropped:
    ui.dragDrop.outside = nil
    ui.dragDrop.dropped = false
  elif not ui.systemDrag.answer.isNil:
    ui.systemDrag.answer(ui.dragDrop.target != 0)


proc mouseInside(ui: Ui): bool =
  let position = ui.mouse.position
  position.x >= 0 and position.y >= 0 and position.x < ui.size.x and position.y < ui.size.y


proc leavesWindow(ui: Ui): bool =
  if ui.mouseInside or ui.dragDrop.outgoing.isEmpty or ui.systemDrag.start.isNil:
    return false

  ui.mouse.buttons[MouseButton.left].down and ui.systemDrag.start(ui.dragDrop.outgoing)


proc trackDrag(ui: var Ui) =
  let button = ui.mouse.buttons[MouseButton.left]

  if ui.dragDrop.source == outsideSource:
    ui.endDrag()

  if not ui.dragDrop.outside.isNil:
    ui.trackOutsideDrag()
    return

  let idle = not button.down and not button.released

  if idle:
    ui.dragDrop.cancelled = false

  if idle or ui.dragDrop.released:
    ui.endDrag()

  if ui.dragDrop.source != 0 and ui.takeEscape():
    ui.endDrag()
    ui.dragDrop.cancelled = true

  if ui.dragDrop.source != 0 and ui.leavesWindow():
    ui.endDrag()
    ui.dragDrop.cancelled = true

  if ui.dragDrop.source == 0:
    return

  ui.findTarget()
  ui.dragDrop.released = button.released


proc seconds(): float64 =
  getMonoTime().ticks.float64 / 1e9


proc beginFrame*(ui: var Ui; events: seq[Event]; size: Vec2; scale: float32; time = -1'f64) =
  ui.time = if time >= 0: time else: seconds()
  ui.size = size
  ui.scale = scale
  ui.atlas.prepare(scale)
  ui.atlas.retireShapes()
  ui.mouse.beginInput()
  ui.keyboard.setLen(0)
  ui.focusSeen = false
  ui.escapeTaken = false

  for event in events:
    ui.mouse.apply(event)
    ui.collectKeyboard(event)
    ui.collectDrag(event)

  ui.hitTest()
  ui.trackDrag()
  ui.trackHover()
  ui.blurOutside()
  ui.navigateFocus()
  ui.drawList.clear()
  ui.nodes.setLen(0)
  ui.stack.setLen(0)
  ui.stack.add ui.nodes.append newNode(0, -1, "", [], emptyShape, ComputedStyle())
  ui.nodes[0].layer = true
  ui.scopes.setLen(0)
  ui.scopes.add 0
  ui.screenPointer = ui.mouse.pointer
  ui.enterSpace(0)
  ui.used.clear()
  ui.scrollBars.clear()
  ui.culledBoxes.setLen(0)
  ui.builtBoxes.setLen(0)
  ui.scrollShift = vec2(0, 0)
  ui.culledFrames.setLen(0)
  ui.placeholderInView = false


proc clipped(clip, box: ClipRect; style: ComputedStyle): ClipRect =
  let inside = clip.intersect(box)
  result = clip

  if style.horizontalOverflow.clips:
    result.position.x = inside.position.x
    result.size.x = inside.size.x

  if style.verticalOverflow.clips:
    result.position.y = inside.position.y
    result.size.y = inside.size.y


proc screen(ui: Ui): ClipRect =
  ClipRect(position: vec2(0, 0), size: ui.size)


proc layerMatrix(ui: Ui; index: int): Mat3 =
  let node {.cursor.} = ui.nodes[index]

  if node.style.transform.isIdentity:
    return mat3()

  let padding = node.style.padding
  let inset = if node.window: vec2(padding.left, padding.top) else: vec2(0, 0)
  let collapsed = node.expandedSize != vec2(0, 0)
  let size = if collapsed: node.expandedSize else: node.size - inset * 2
  let pivot = node.position + inset + size * node.style.transformOrigin
  node.style.transform.around(pivot)


proc floats(node: Node): bool =
  node.kind == floatingNode or node.parent < 0


proc spaceMatrix(ui: Ui; index: int): Mat3 =
  result = ui.layerMatrix(index)
  let node {.cursor.} = ui.nodes[index]

  if node.kind == floatingNode and not node.detached:
    result = ui.spaces[ui.nodeSpaces[node.parent]].world * result

  if result.isTranslation:
    result = translate(result.shift.snapped(ui.scale))


proc limited(clip: ClipRect; length: float32): ClipRect =
  let size = min(clip.size, vec2(length, length))
  ClipRect(position: clip.position + (clip.size - size) / 2, size: size)


proc layerShadow(ui: Ui; shadow: Shadow): LayerShadow =
  LayerShadow(offset: shadow.offset * ui.scale, deviation: shadow.blur * ui.scale * 0.5, color: shadow.color)


proc backdropNode(ui: Ui; index: int): int =
  if ui.nodes[index].window:
    return index + 1

  index


proc contentFeather(ui: Ui; index: int): Feather =
  let node {.cursor.} = ui.nodes[ui.backdropNode(index)]
  ui.feathering(node.position, node.size, node.style.radiiOf, ui.nodes[index].style.contentFeather)


proc layerEffects(ui: Ui; node: Node; opacity: float32): LayerEffects =
  LayerEffects(
    opacity: opacity,
    deviation: node.style.blur * ui.scale * 0.5,
    shadow: ui.layerShadow(node.style.contentShadow),
    innerShadow: ui.layerShadow(node.style.innerContentShadow)
  )


proc effectReach(ui: Ui; node: Node): float32 =
  if not node.layer:
    return

  let effects = ui.layerEffects(node, 1)
  effects.effectReach / ui.scale


proc visibleThrough(ui: Ui; space: Space; box: ClipRect; margin: float32): ClipRect =
  result = ClipRect(position: box.position - ui.size, size: box.size + ui.size * 2)

  if space.invertible:
    let low = space.bounds.position
    let extent = space.matrix.inverse.extent(low, low + space.bounds.size)

    if extent.bounded:
      let seen = ClipRect(position: extent.low, size: extent.high - extent.low)
      result = result.intersect(seen.grown(margin))

  result = result.limited(layerReach / ui.scale)


proc addSpace(ui: var Ui; index: int; clip: ClipRect): int =
  let node {.cursor.} = ui.nodes[index]
  let parent = if node.floats: 0 else: ui.nodeSpaces[node.parent]
  let matrix = if node.layer: ui.spaceMatrix(index) else: mat3()
  let reach = ui.effectReach(node)

  if matrix.isIdentity and reach <= 0:
    return parent

  let world = ui.spaces[parent].world * matrix
  let bounds = if node.floats: ui.screen else: clip
  var space = Space(parent: parent, matrix: matrix, world: world, bounds: bounds, invertible: world.isInvertible)

  if space.invertible:
    space.inverse = world.inverse

  space.content = ui.visibleThrough(space, ClipRect(position: node.position, size: node.size), reach)
  ui.spaces.add space
  ui.spaces.high


proc hasOwnSpace(ui: Ui; index: int): bool =
  let node {.cursor.} = ui.nodes[index]
  let inherited = if node.floats: 0 else: ui.nodeSpaces[node.parent]
  ui.nodeSpaces[index] != inherited


proc beginSpaces(ui: var Ui) =
  ui.spaces.setLen(0)
  ui.spaces.add Space(matrix: mat3(), world: mat3(), inverse: mat3(), invertible: true, content: ui.screen)
  ui.nodeSpaces.setLen(ui.nodes.len)
  ui.nodeSpaces[0] = ui.addSpace(0, ui.screen)


proc nodeClip(ui: Ui; index: int; inherited: ClipRect): ClipRect =
  if ui.hasOwnSpace(index):
    return ui.spaces[ui.nodeSpaces[index]].content

  if ui.nodes[index].kind == floatingNode:
    return ui.screen

  inherited


proc carried(bounds: Bounds; shift: Vec2; space: int): Bounds =
  result = bounds
  result.space = space
  result.position += shift
  result.textPosition += shift


proc carryBounds(ui: var Ui; culled: CulledBox) =
  let shift = ui.nodes[culled.node].position - ui.previousBounds.getOrDefault(culled.id).position

  for id in ui.cullRecords[culled.id].ids:
    ui.previousBounds.withValue(id, bounds):
      ui.currentBounds[id] = bounds[].carried(shift, ui.nodeSpaces[culled.node])

  let node {.cursor.} = ui.nodes[culled.node]
  let box = ClipRect(position: node.position, size: max(node.size, node.content))
  ui.placeholderInView = ui.placeholderInView or not ui.currentBounds[culled.id].clip.intersect(box).isEmpty


proc rememberCulledSizes(ui: var Ui) =
  for built in ui.builtBoxes:
    let node {.cursor.} = ui.nodes[built.node]
    ui.cullRecords[built.id].inner = max(node.content - node.style.insetTotal, vec2(0, 0))


proc carryCulledBounds(ui: var Ui) =
  for culled in ui.culledBoxes:
    ui.carryBounds(culled)


proc recordBounds(ui: var Ui) =
  var clips = newSeq[ClipRect](ui.nodes.len)
  ui.beginSpaces()
  clips[0] = ui.nodeClip(0, ui.screen)
  ui.currentBounds[ui.nodes[0].id] = Bounds(size: ui.size, clip: clips[0], space: ui.nodeSpaces[0])

  for index in 1 ..< ui.nodes.len:
    let node {.cursor.} = ui.nodes[index]
    ui.nodeSpaces[index] = ui.addSpace(index, clips[node.parent])
    let clip = ui.nodeClip(index, clips[node.parent])
    clips[index] = clip.clipped(node.paddingBox, node.style)
    let parent = ui.nodes[node.parent].id
    ui.currentBounds[node.id] = Bounds(
      parent: parent,
      position: node.position,
      size: node.size,
      textPosition: node.textPosition,
      clip: clip,
      content: node.content,
      scroll: node.scroll,
      scrollable: node.scrollable,
      scrollPort: node.scrollPort,
      horizontalScroll: node.scrollable and node.style.horizontalOverflow.scrolls,
      verticalScroll: node.scrollable and node.style.verticalOverflow.scrolls,
      floating: node.kind == floatingNode,
      window: node.window,
      grip: node.grip,
      space: ui.nodeSpaces[index]
    )

  ui.carryCulledBounds()


proc lookup(ui: Ui; id: Id): Bounds =
  if id in ui.indices:
    let node {.cursor.} = ui.nodes[ui.indices[id]]
    return Bounds(position: node.position, size: node.size)

  ui.previousBounds.getOrDefault(id)


proc area*(ui: Ui; handle: Handle): Area =
  let bounds = ui.previousBounds.getOrDefault(handle.id)
  Area(position: bounds.position, size: bounds.size, content: bounds.content)


proc resolve(ui: Ui; anchor: Anchor; parent: Id): Vec2 =
  if anchor.kind == pointAnchor:
    return anchor.offset

  let target = if anchor.kind == parentAnchor: parent else: anchor.target
  let bounds = ui.lookup(target)
  bounds.position + bounds.size * anchor.fraction + anchor.offset


proc resolve(ui: Ui; current, next: Knot; parent: Id): ResolvedSpan =
  ResolvedSpan(
    start: ui.resolve(current.point, parent),
    after: ui.resolve(current.after, parent),
    before: ui.resolve(next.before, parent),
    finish: ui.resolve(next.point, parent),
    hasAfter: current.after.kind != noAnchor,
    hasBefore: next.before.kind != noAnchor
  )


proc lineSpans(ui: Ui; node: Node): seq[ResolvedSpan] =
  let parent = ui.nodes[node.parent].id

  for index in 0 ..< node.knots.len - 1:
    result.add ui.resolve(node.knots[index], node.knots[index + 1], parent)


proc linePieces(ui: Ui; spans: seq[ResolvedSpan]; error: float32): seq[CurvePiece] =
  for span in spans:
    result.add span.pieces(error / ui.scale)


proc drawSolidLine(ui: Ui; style: ComputedStyle; spans: seq[ResolvedSpan]; pieces: seq[CurvePiece]) =
  let dash = style.dash
  let width = style.strokeWidth * ui.scale

  if dash.spacing <= 0:
    ui.drawList.addLine(spans, brush(style.stroke, width), ui.scale)
    return

  ui.drawList.addDashes(
    pieces.dashRuns(dash.length, dash.spacing),
    brush(style.stroke, width, dash.roundness),
    ui.scale
  )


proc drawTranslucentLine(ui: Ui; style: ComputedStyle; pieces: seq[CurvePiece]) =
  let dash = style.dash

  if dash.spacing <= 0:
    ui.drawList.addCurve(pieces, style.stroke, style.strokeWidth, ui.scale)
    return

  for run in pieces.dashRuns(dash.length, dash.spacing):
    ui.drawList.addCurve(
      run.pieces,
      style.stroke,
      style.strokeWidth,
      ui.scale,
      dash.roundness,
      run.startTangent,
      run.finishTangent
    )


proc drawLine(ui: var Ui; node: Node; clip: ClipRect) =
  let spans = ui.lineSpans(node)
  let translucent = node.style.stroke.a < 1
  let pieces = ui.linePieces(spans, if translucent: translucentError else: solidError)
  let reach = node.style.strokeWidth * 0.5 + lineSlop
  let parent = ui.nodes[node.parent].id
  ui.currentBounds[node.id] = Bounds(
    parent: parent,
    clip: clip,
    pieces: pieces,
    reach: reach,
    space: ui.currentBounds[node.id].space
  )

  if clip.isEmpty:
    return

  ui.drawList.clip = clip.scaled(ui.scale)

  if translucent:
    ui.drawTranslucentLine(node.style, pieces)
  else:
    ui.drawSolidLine(node.style, spans, pieces)


proc grown(area: ClipRect; margin: Vec2): ClipRect =
  ClipRect(position: area.position - margin, size: area.size + margin * 2)


proc covering(a, b: ClipRect): ClipRect =
  let low = min(a.position, b.position)
  let high = max(a.position + a.size, b.position + b.size)
  ClipRect(position: low, size: high - low)


proc shadowReach(shadow: Shadow): Vec2 =
  if shadow.color.a <= 0:
    return vec2(0, 0)

  let spread = max(shadow.blur, 1) * 1.5'f32
  abs(shadow.offset) + vec2(spread, spread)


proc paintedArea(node: Node): ClipRect =
  let edge = vec2(1, 1)
  let box = ClipRect(position: node.position, size: node.size)
  result = box.grown(node.style.boxShadow.shadowReach + edge)

  if node.text.len > 0:
    let slack = vec2(node.style.fontSize, node.style.fontSize)
    let textSize = vec2(max(node.textSize.x, node.alignedWidth), node.textSize.y)
    result = result.covering(ClipRect(position: node.textPosition, size: textSize).grown(slack))


proc paint(ui: var Ui; node: Node; clip: ClipRect) =
  ui.drawList.clip = clip.scaled(ui.scale)
  ui.drawBox(node.position, node.size, node.style)

  if node.text.len > 0:
    ui.drawText(node.textPosition, node)


proc backdropMask(ui: Ui; id: ImageId): BackdropMask =
  let index = ui.atlas.imageIndex(id)

  if index < 0:
    return

  BackdropMask(texture: imageTexture(index), flipped: ui.atlas.images[index].flipped)


proc addGrip(ui: var Ui; id: Id; hit: GizmoHit; clip: ClipRect; parent: Node) =
  ui.currentBounds[id].hit = hit
  ui.currentBounds[id].clip = clip

  if parent.style.clickThrough:
    return

  ui.currentOrder.add id
  ui.currentBounds[id].inert = parent.style.disabled


proc drawGizmos(ui: var Ui; node: Node) =
  let parent {.cursor.} = ui.nodes[node.parent]
  let area = ClipRect(position: parent.position, size: parent.size)
  let clip = ui.currentBounds[node.id].clip.intersect(area)
  let depth = ui.backdropMask(node.gizmos.depth)

  if clip.isEmpty:
    return

  ui.drawList.clip = clip.scaled(ui.scale)
  let hits = ui.drawList.paintGizmos(node.gizmos, area.scaled(ui.scale), ui.scale, depth.texture, depth.flipped)

  for index, id in node.gizmos.grips:
    ui.addGrip(id, hits[index], clip, parent)


proc drawNode(ui: var Ui; index: int) =
  let node {.cursor.} = ui.nodes[index]

  if node.kind == gizmoNode:
    ui.drawGizmos(node)
    return

  if node.kind == gripNode:
    return

  let clip = ui.currentBounds[node.id].clip

  if not node.style.clickThrough:
    ui.currentOrder.add node.id
    ui.currentBounds[node.id].inert = node.style.disabled

  if node.kind == lineNode:
    ui.drawLine(node, clip)
    return

  if clip.isEmpty:
    return

  if not clip.intersect(node.paintedArea).isEmpty:
    ui.paint(node, clip)

  if node.style.outline > 0:
    ui.outlined.add index


proc outlineClip(ui: Ui; node: Node): ClipRect =
  let spread = max(node.style.outlineOffset + node.style.outline, 0)
  let bounds {.cursor.} = ui.currentBounds[node.id]
  let clip = bounds.clip
  let grown = ClipRect(position: clip.position - vec2(spread, spread), size: clip.size + vec2(spread, spread) * 2)
  grown.intersect(ui.spaces[bounds.space].content)


proc drawOutlines(ui: var Ui; first: int) =
  for position in first ..< ui.outlined.len:
    let node {.cursor.} = ui.nodes[ui.outlined[position]]
    ui.drawList.clip = ui.outlineClip(node).scaled(ui.scale)
    ui.drawOutline(node.position, node.size, node.style)

  ui.outlined.setLen(first)


proc position(ui: Ui; placement: Placement; size: Vec2; parent: Id): Vec2 =
  ui.resolve(placement.target, parent) - size * placement.pivot


proc flipped(placement: Placement): Placement =
  result = placement
  result.pivot = vec2(1, 1) - placement.pivot

  if placement.target.kind == pointAnchor:
    return

  result.target.fraction = vec2(1, 1) - placement.target.fraction
  result.target.offset = -placement.target.offset


proc overflow(position, size, screen: Vec2): Vec2 =
  max(-position, vec2(0, 0)) + max(position + size - screen, vec2(0, 0))


proc place(ui: Ui; node: Node; size: Vec2): Vec2 =
  let parent = ui.nodes[node.parent].id
  let preferred = ui.position(node.placement, size, parent)

  if node.placement.pinned:
    return preferred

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


proc layoutFloating(ui: var Ui) =
  for index in 1 ..< ui.nodes.len:
    if ui.nodes[index].kind == floatingNode:
      let size = ui.nodes.measureFloating(index, ui.size.x)
      let position = ui.floatingPosition(ui.nodes[index], size)
      ui.nodes.arrangeFloating(index, position, size)


proc owners(ui: Ui): seq[int] =
  result = newSeq[int](ui.nodes.len)

  for index in 1 ..< ui.nodes.len:
    let node {.cursor.} = ui.nodes[index]
    result[index] = if node.kind == floatingNode: index else: result[node.parent]


proc windowOrders(ui: Ui): seq[int] =
  result = newSeq[int](ui.nodes.len)

  for index in 1 ..< ui.nodes.len:
    let node {.cursor.} = ui.nodes[index]
    result[index] = if node.window and not node.modal: node.order else: result[node.parent]


proc layerRoots(ui: Ui; owners: seq[int]): seq[int] =
  let orders = ui.windowOrders
  var layers = newSeq[int](ui.nodes.len)
  var overlays: seq[(int, int, int)]

  for index in 1 ..< ui.nodes.len:
    if ui.nodes[index].kind == floatingNode:
      let parentLayer = layers[owners[ui.nodes[index].parent]]
      layers[index] = max(ui.nodes[index].style.zOrder, parentLayer)
      overlays.add (layers[index], orders[index], index)

  overlays.sort()
  result = @[0]

  for overlay in overlays:
    result.add overlay[2]


proc trackWindow(ui: var Ui; node: Node) =
  if not node.window or node.modal:
    return

  ui.currentFrontWindow = node.id
  ui.currentTopOrder = max(ui.currentTopOrder, node.order)


proc trackWindows(ui: var Ui; roots: openArray[int]) =
  ui.currentFrontWindow = 0
  ui.currentTopOrder = 0

  for root in roots:
    ui.trackWindow(ui.nodes[root])


proc subtreeEnds(ui: Ui): seq[int] =
  result = newSeq[int](ui.nodes.len)

  for index in countdown(ui.nodes.high, 1):
    result[index] = max(result[index], index + 1)
    let parent = ui.nodes[index].parent
    result[parent] = max(result[parent], result[index])


proc inheritedOpacities(ui: Ui): seq[float32] =
  result = newSeq[float32](ui.nodes.len)
  result[0] = ui.nodes[0].style.opacity

  for index in 1 ..< ui.nodes.len:
    let node {.cursor.} = ui.nodes[index]
    let own = if node.layer: node.style.opacity else: 1'f32
    let inherited = if node.detached: 1'f32 else: result[node.parent]
    result[index] = inherited * own


proc blurBackdrop(ui: var Ui; index: int; opacity: float32; transformed: bool) =
  let node {.cursor.} = ui.nodes[ui.backdropNode(index)]
  let feather = ui.contentFeather(index)
  let faded = opacity < 1 or feather.fades or not node.style.feather.isEmpty
  let covered = not faded and node.style.background.a >= 1 and node.style.blur <= 0
  let mask = ui.backdropMask(node.style.backdropMask)
  let maskMissing = node.style.backdropMask != ImageId(0) and mask.texture == 0

  if index == 0 or covered or maskMissing:
    return

  let space {.cursor.} = ui.spaces[ui.nodeSpaces[index]]
  let matrix = if transformed: space.matrix else: mat3()
  let bounds = if transformed: space.bounds else: ui.currentBounds[node.id].clip
  ui.drawList.addBackdropBlur(
    ClipRect(position: node.position, size: node.size).scaled(ui.scale),
    node.style.radiiOf * ui.scale,
    node.style.backdropBlur.blur * ui.scale * 0.5,
    opacity,
    matrix.rescaled(ui.scale),
    bounds.scaled(ui.scale),
    node.style.backdropBlur.offset * ui.scale,
    mask,
    feather
  )


proc openLayer(ui: var Ui; index: int; opacity: float32) =
  let transformed = ui.hasOwnSpace(index)
  ui.blurBackdrop(index, opacity, transformed)
  var effects = ui.layerEffects(ui.nodes[index], opacity)
  effects.feather = ui.contentFeather(index)
  let composited = opacity < 1 or transformed or effects.feather.fades
  ui.openLayers.add OpenLayer(firstOutline: ui.outlined.len, composited: composited)

  if composited:
    let space = if transformed: ui.spaces[ui.nodeSpaces[index]] else: Space(matrix: mat3())
    ui.drawList.openLayer(
      effects,
      space.matrix.rescaled(ui.scale),
      space.bounds.scaled(ui.scale)
    )


proc drawFlowLayer(ui: var Ui; members, ends: seq[int]; first: int)


proc drawRaised(ui: var Ui; members, ends: seq[int]) =
  for layer in ui.openLayers[^1].raised.sorted:
    ui.drawFlowLayer(members, ends, layer.position)


proc closeLayer(ui: var Ui; members, ends: seq[int]) =
  ui.drawOutlines(ui.openLayers[^1].firstOutline)
  ui.drawRaised(members, ends)

  if ui.openLayers.pop().composited:
    ui.drawList.closeLayer()


proc drawMember(ui: var Ui; members, ends: seq[int]; position: int): int =
  let index = members[position]
  let node {.cursor.} = ui.nodes[index]

  if not node.layer or node.kind != boxNode:
    ui.drawNode(index)
    return position + 1

  if node.style.zOrder > 0:
    ui.openLayers[^1].raised.add (node.style.zOrder, position)
  else:
    ui.drawFlowLayer(members, ends, position)

  members.lowerBound(ends[index])


proc drawMembers(ui: var Ui; members, ends: seq[int]; first, finish: int) =
  var position = first

  while position < finish:
    position = ui.drawMember(members, ends, position)


proc drawFlowLayer(ui: var Ui; members, ends: seq[int]; first: int) =
  let index = members[first]
  ui.openLayer(index, ui.nodes[index].style.opacity)
  ui.drawNode(index)
  ui.drawMembers(members, ends, first + 1, members.lowerBound(ends[index]))
  ui.closeLayer(members, ends)


proc drawLayers(ui: var Ui) =
  let owners = ui.owners
  let ends = ui.subtreeEnds
  let opacities = ui.inheritedOpacities
  var members = newSeq[seq[int]](ui.nodes.len)

  for index in 1 ..< ui.nodes.len:
    members[owners[index]].add index

  let roots = ui.layerRoots(owners)
  ui.trackWindows(roots)

  for root in roots:
    ui.openLayer(root, opacities[root])
    ui.drawMembers(members[root], ends, 0, members[root].len)
    ui.closeLayer(members[root], ends)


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
  let image {.cursor.} = ui.atlas.images[index]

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

  for (index, handle, animated) in ui.atlas.attachedImages:
    ui.drawList.textureUpdates.add TextureUpdate(
      texture: imageTexture(index),
      native: true,
      animated: animated,
      handle: handle
    )

  ui.atlas.removedImages.setLen(0)
  ui.atlas.addedImages.setLen(0)
  ui.atlas.attachedImages.setLen(0)


proc restoreFocus(ui: var Ui) =
  var kept: seq[FocusReturn]
  var restored = -1

  for index, entry in ui.focusReturns:
    if entry.trap in ui.focusTraps:
      kept.add entry
    elif restored < 0:
      restored = index

  if restored >= 0 and ui.focusId == 0:
    ui.takeFocus(ui.focusReturns[restored].target)

  ui.focusReturns = kept


proc enterTrap(ui: var Ui; trap: Id) =
  if trap in ui.previousFocusTraps:
    return

  let index = ui.focusStops.findStop(ui.focusId)

  if index >= 0 and ui.focusStops[index].trap == trap:
    return

  ui.takeFocus(0)
  let entries = ui.tabEntries(ui.focusStops, trap)

  if ui.focusVisible and entries.len > 0:
    ui.takeFocus(entries[0].id)
    ui.revealId = entries[0].id


proc fallbackStop(ui: Ui; lost: int): Id =
  let trap = ui.previousFocusStops[lost].trap

  for index in countdown(lost - 1, 0):
    let current = ui.focusStops.findStop(ui.previousFocusStops[index].id)

    if result == 0 and current >= 0 and ui.focusStops[current].trap == trap and not ui.focusStops[current].typing:
      result = ui.focusStops[current].id


proc settleFocus(ui: var Ui) =
  if not ui.focusSeen:
    let lost = ui.previousFocusStops.findStop(ui.focusId)
    ui.focusId = 0

    if lost >= 0 and ui.previousFocusStops[lost].trap in ui.focusTraps & 0:
      ui.takeFocus(ui.fallbackStop(lost))

  ui.restoreFocus()
  let traps = ui.focusTraps

  for trap in traps:
    ui.enterTrap(trap)

  swap(ui.previousFocusStops, ui.focusStops)
  ui.focusStops.setLen(0)
  swap(ui.previousFocusTraps, ui.focusTraps)
  ui.focusTraps.setLen(0)
  ui.focusGroups.setLen(0)
  ui.focusPending = false

  if ui.revealReady:
    ui.revealId = 0


proc defaultCursor(ui: var Ui; node: int; cursor: MouseCursor) =
  let style {.cursor.} = ui.nodes[node].style

  if style.cursor.isSome or style.disabled:
    return

  ui.nodes[node].style.cursor = some(cursor)


proc cursorNode(ui: Ui): int =
  let dragged = if ui.dragDrop.released: Id(0) else: ui.dragDrop.source

  for id in [dragged, ui.activeIds[MouseButton.left], ui.cursorId]:
    if id != 0 and id in ui.indices:
      return ui.indices[id]


proc inheritsCursor(node: Node): bool =
  node.style.cursor.isNone and node.parent >= 0 and node.kind != floatingNode


proc resolveCursor(ui: Ui): MouseCursor =
  var index = ui.cursorNode

  while ui.nodes[index].inheritsCursor:
    index = ui.nodes[index].parent

  ui.nodes[index].style.cursor.get(arrowCursor)


proc endFrame*(ui: var Ui): DrawList =
  ui.indices.clear()

  for index in 0 ..< ui.nodes.len:
    ui.indices[ui.nodes[index].id] = index

  ui.nodes.layout(ui.size)
  ui.layoutFloating()
  ui.rememberCulledSizes()
  ui.nodes.snapToPixels(ui.scale)
  ui.recordBounds()
  ui.drawLayers()

  ui.uploadPage(ui.atlas.alpha, atlasTexture, alpha)
  ui.uploadPage(ui.atlas.color, colorTexture, rgba)
  ui.uploadImages()

  for button, state in ui.mouse.buttons:
    if state.released:
      ui.activeIds[button] = 0

  ui.mouseCursor = ui.resolveCursor
  ui.usePointer(ui.screenPointer)
  ui.outerPointers.setLen(0)
  swap(ui.previousBounds, ui.currentBounds)
  swap(ui.previousSpaces, ui.spaces)
  swap(ui.previousScrollBars, ui.scrollBars)
  ui.currentBounds.clear()
  swap(ui.previousOrder, ui.currentOrder)
  ui.currentOrder.setLen(0)
  swap(ui.dragDrop.previousSources, ui.dragDrop.sources)
  ui.dragDrop.sources.clear()
  swap(ui.dragDrop.previousCandidates, ui.dragDrop.candidates)
  ui.dragDrop.candidates.setLen(0)
  ui.settleFocus()
  ui.frontWindow = ui.currentFrontWindow
  ui.topOrder = ui.currentTopOrder
  ui.drawList


proc culledInView*(ui: Ui): bool =
  ui.placeholderInView


template frame*(ui: var Ui; events: seq[Event]; size: Vec2; scale: float32; body: untyped): DrawList =
  ui.beginFrame(events, size, scale)

  try:
    body
  finally:
    discard

  var drawList = ui.endFrame()

  if ui.culledInView:
    ui.beginFrame(@[], size, scale)

    try:
      body
    finally:
      discard

    drawList = ui.endFrame()

  drawList


template frame*(ui: var Ui; events: seq[Event]; size: Vec2; scale: float32; time: float64; body: untyped): DrawList =
  ui.beginFrame(events, size, scale, time)

  try:
    body
  finally:
    discard

  var drawList = ui.endFrame()

  if ui.culledInView:
    ui.beginFrame(@[], size, scale, time)

    try:
      body
    finally:
      discard

    drawList = ui.endFrame()

  drawList


{.pop.}

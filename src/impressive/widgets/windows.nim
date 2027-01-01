{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/options
import std/macros
import std/sets
import std/tables
import std/importutils
import vmath
import chroma
import ../style
import ../text
import ../layout
import ../image
import ../transform
import ../core {.all.}
import common {.all.}
import scrollboxes {.all.}
import dock {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(ButtonState)
privateAccess(Mouse)
privateAccess(Pointer)
privateAccess(DockDrag)
privateAccess(DockWindow)
privateAccess(DockSpaceFrame)
privateAccess(WindowFrame)
privateAccess(Bounds)
privateAccess(DockedTab)

const
  windowGrip = 4'f32
  windowVisible = 40'f32
  windowCornerReach = 12'f32
  windowTitleFallback = 28'f32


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


proc openWindowFrame(ui: var Ui; id: Id; state: WindowState; modal: bool): Handle =
  let parent = ui.stack[^1]
  result = ui.interact(id, ui.nodes[parent].style.disabled)
  let frameStyle = if modal: @[padding(windowGrip), zOrder(2)] else: @[padding(windowGrip)]
  let computed = ui.computeStyle(result, [windowFrameClass], [], frameStyle, {})
  result.node = ui.openFloating(result, [windowFrameClass], computed)
  ui.nodes[result.node].window = true
  ui.nodes[result.node].detached = true
  ui.nodes[result.node].modal = modal
  ui.nodes[result.node].order = state.order


proc probeStyle(ui: var Ui; id: Id; class: openArray[Class]; style: openArray[Property]): ComputedStyle =
  var handle = ui.interact(id, false)
  ui.computeStyle(handle, class, [windowFrameClass], style, {})


proc backdrop(ui: var Ui; frame: Id) =
  let cover = ui.layerAt(
    hash((frame, hash("backdrop"))),
    at(vec2(0, 0)),
    [modalBackdropClass],
    [width(ui.size.x), height(ui.size.y)]
  )
  ui.nodes[cover.node].detached = true
  ui.closeBox(cover)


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


proc resizeSpan(
  start, length, delta, minimum, maximum: float32;
  lowEdge, highEdge: bool
): tuple[start, length: float32] =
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


proc holdOppositeEdges(ui: Ui; state: var WindowState; style: ComputedStyle) =
  let start = ui.resizeStart
  let before = start.position + start.size * style.transformOrigin
  let shift = state.position + state.size * style.transformOrigin - before
  state.position += style.transform.linear(shift) - shift


proc resize(ui: Ui; state: var WindowState; style: ComputedStyle) =
  let delta = ui.mouse.position - ui.mouse.buttons[MouseButton.left].pressPosition
  let edges = ui.resizeEdges
  let start = ui.resizeStart
  let horizontal = resizeSpan(
    start.position.x,
    start.size.x,
    delta.x,
    style.minWidth.pixelsOr(0),
    style.maxWidth.pixelsOr(Inf),
    leftEdge in edges,
    rightEdge in edges
  )
  let vertical = resizeSpan(
    start.position.y,
    start.size.y,
    delta.y,
    style.minHeight.pixelsOr(0),
    style.maxHeight.pixelsOr(Inf),
    topEdge in edges,
    bottomEdge in edges
  )
  state.position = vec2(horizontal.start, vertical.start)
  state.size = vec2(horizontal.length, vertical.length)
  ui.holdOppositeEdges(state, style)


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
    ui.defaultCursor(frame.node, cursor)


proc applySize(ui: var Ui; window: Handle; state: var WindowState) =
  if state.size == vec2(0, 0):
    return

  let style = ui.nodes[window.node].style
  state.size.x = state.size.x.bounded(style.minWidth.pixelsOr(0), style.maxWidth.pixelsOr(Inf))
  ui.nodes[window.node].style.width = state.size.x.pixels

  if state.collapsed:
    return

  state.size.y = state.size.y.bounded(style.minHeight.pixelsOr(0), style.maxHeight.pixelsOr(Inf))
  ui.nodes[window.node].style.height = state.size.y.pixels


proc fitScreen(ui: var Ui; window: Handle) =
  let room = max(ui.size - vec2(windowVisible, windowVisible) * 2, vec2(0, 0))
  let style = ui.nodes[window.node].style
  let maximumWidth = min(style.maxWidth.pixelsOr(Inf), room.x)
  let maximumHeight = min(style.maxHeight.pixelsOr(Inf), room.y)
  ui.nodes[window.node].style.maxWidth = maximumWidth.pixels
  ui.nodes[window.node].style.maxHeight = maximumHeight.pixels


proc drag(ui: var Ui; state: var WindowState; title: Handle) =
  if title.mouseDown:
    ui.windowGrab = ui.screenPointer.position - state.position

  if title.held:
    state.position = ui.screenPointer.position - ui.windowGrab


proc styleLayer(ui: var Ui; frame: Handle; style: ComputedStyle) =
  ui.nodes[frame.node].style.opacity = style.opacity
  ui.nodes[frame.node].style.blur = style.blur
  ui.nodes[frame.node].style.contentShadow = style.contentShadow
  ui.nodes[frame.node].style.innerContentShadow = style.innerContentShadow
  ui.nodes[frame.node].style.contentFeather = style.contentFeather
  ui.nodes[frame.node].style.transform = style.transform
  ui.nodes[frame.node].style.transformOrigin = style.transformOrigin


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


proc titleBar(ui: var Ui; state: var WindowState; title: string; collapsible: bool): tuple[bar: Handle, closed: bool] =
  result.bar = ui.boxAt(hash("title"), "", [windowTitleClass], [], state.collapsed)

  if collapsible and ui.windowButton("collapse", windowCollapseClass, state.collapsed):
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


proc keepPivot(ui: var Ui; window: WindowFrame; state: WindowState) =
  if state.collapsed:
    ui.nodes[window.frame.node].expandedSize = ui.nodes[window.window.node].style.limited(state.size)


proc openWindowBody(ui: var Ui; frame: var WindowFrame; state: var WindowState) =
  let style = ui.nodes[frame.window.node].style
  frame.scrolls = style.scrollsAny

  if frame.scrolls:
    frame.scrollBody = ui.openScrollBox(hash("body"), state.scroll, [windowBodyClass], style.overflowStyle)
    return

  frame.plainBody = ui.boxAt(hash("body"), "", [windowBodyClass], [])


proc undock(ui: var Ui; id: Id; state: var WindowState; tab: DockedTab) =
  state.position = ui.screenPointer.position - tab.grab

  if state.size == vec2(0, 0):
    state.size = tab.size

  state.collapsed = false
  state.order = ui.topOrder + 1
  ui.windowGrab = tab.grab
  ui.activeIds[MouseButton.left] = windowTitleId(id)


proc openDockedWindow(
  ui: var Ui;
  id: Id;
  place: DockPlace;
  state: var WindowState;
  title: string;
  class: openArray[Class];
  style: openArray[Property]
): WindowFrame =
  let tab = ui.dockTab(place, title, title)

  if tab.closed:
    state.open = false

  if tab.undocked:
    ui.undock(id, state, tab)

  if not tab.shown:
    return

  result.shown = true
  result.docked = true
  result.expanded = true
  result.dockWindow = ui.openDockPanel(place, id)
  result.window = ui.openBox(
    ui.scopedId(hash("window")),
    "",
    withClass(windowClass, class),
    @style & @[grow(1), shrink(1), minWidth(0), minHeight(0)],
    false
  )
  ui.openWindowBody(result, state)


proc restoreWindow(ui: var Ui; state: var WindowState; title: string) =
  if ui.pendingWindows.len == 0:
    return

  var saved: WindowState

  if ui.pendingWindows.pop(title, saved):
    saved.scroll = state.scroll
    state = saved


proc takeReleased(ui: var Ui; state: var WindowState; title: string) =
  var released: WindowState

  if not ui.dockReleased.pop(title, released):
    return

  state.position = released.position
  state.size = released.size
  state.order = released.order
  state.collapsed = false


proc recordWindow(ui: var Ui; state: var WindowState; title: string) =
  ui.restoreWindow(state, title)
  var record = state
  record.scroll = vec2(0, 0)
  ui.windowRecords[title] = record


proc raiseWindow(ui: var Ui; state: var WindowState; id: Id; modal: bool; classes: var seq[Class]) =
  if modal:
    classes.add modalClass
    state.collapsed = false
    ui.backdrop(id)
  else:
    ui.bringToFront(state, id)


proc resizeWindow(ui: var Ui; state: var WindowState; frame: Handle; style: ComputedStyle) =
  ui.beginResize(state, frame)

  if frame.resizing(state, style):
    ui.resize(state, style)

  ui.showResizeCursor(frame, state, style)


proc centerOnOpen(ui: Ui; state: var WindowState; previous: WindowState) =
  if previous.open or state.position != previous.position or state.size == vec2(0, 0):
    return

  state.position = (ui.size - state.size) / 2


proc openWindow*(
  ui: var Ui;
  site: Id;
  state: var WindowState;
  title: string;
  class: openArray[Class];
  style: openArray[Property]
): WindowFrame =
  let previous = ui.windowRecords.getOrDefault(title)
  ui.takeReleased(state, title)
  ui.recordWindow(state, title)
  ui.presentInDock(title)

  if not state.open:
    return

  let id = ui.scopedId(site)
  var classes = withClass(windowClass, class)
  let modal = ui.probeStyle(windowBoxId(id), classes, style).modal

  if modal:
    ui.centerOnOpen(state, previous)
  else:
    let place = ui.dockedPlace(title)

    if place.leaf >= 0:
      return ui.openDockedWindow(id, place, state, title, class, style)

  ui.adoptMeasured(state, id)
  result.shown = true
  result.modal = modal
  ui.raiseWindow(state, id, modal, classes)
  result.frame = ui.openWindowFrame(id, state, modal)
  let front = modal or id == ui.frontWindow
  let fixed = if modal: @[resizable(false)] else: @[]
  result.window = ui.openBox(
    ui.scopedId(hash("window")),
    "",
    classes,
    @style & fixed & state.sizeProperties,
    false,
    front
  )
  ui.nodes[result.window.node].style.resolveOnScreen(ui.size)

  if state.collapsed:
    ui.nodes[result.window.node].style.aspectRatio = none(float32)

  let windowStyle = ui.nodes[result.window.node].style
  ui.styleLayer(result.frame, windowStyle)
  ui.resizeWindow(state, result.frame, windowStyle)
  ui.applySize(result.window, state)
  ui.fitScreen(result.window)
  let caption = ui.titleBar(state, title, not modal)
  result.closed = caption.closed

  if windowStyle.movable:
    ui.drag(state, caption.bar)

  if not modal:
    ui.dragOverDock(DockDrag(key: title, frame: -1, window: id), caption.bar)

  ui.keepOnScreen(state, id)
  ui.pin(result.frame, state, windowStyle)

  if not modal and ui.dockSpaces.len > 0:
    ui.dockSpaces[^1].windows.add DockWindow(id: id, node: result.frame.node, title: title, state: state)

  ui.keepPivot(result, state)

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

  if frame.docked:
    ui.closeDockPanel(frame.dockWindow)
    return frame.window

  result = ui.closeBox(frame.frame)
  result.closed = frame.closed

  if frame.modal and ui.takeEscape:
    state.open = false
    result.closed = true


template window*(
  ui: var Ui;
  state: var WindowState;
  title: string;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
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


{.pop.}

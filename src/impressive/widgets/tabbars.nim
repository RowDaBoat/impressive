{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/algorithm
import std/hashes
import std/macros
import std/sets
import std/tables
import std/importutils
import vmath
import chroma
import ../style
import ../text
import ../layout
import ../theme
import ../image
import ../core {.all.}
import common {.all.}
import scrollboxes {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Mouse)
privateAccess(TabsState)
privateAccess(TabsFrame)
privateAccess(Bounds)


proc openTabsPanel(ui: var Ui; frame: var TabsFrame; state: var TabsState) =
  let style = ui.nodes[frame.root.node].style
  frame.scrolls = style.scrollsAny

  if frame.scrolls:
    frame.scrollBody = ui.openScrollBox(hash("panel"), state.scroll, [tabPanelClass], style.overflowStyle)
    return

  frame.plainBody = ui.boxAt(hash("panel"), "", [tabPanelClass], [])


proc openTabs*(
  ui: var Ui;
  site: Id;
  state: var TabsState;
  orientation: Orientation;
  class: openArray[Class];
  style: openArray[Property]
) =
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


proc tabButton(
  ui: var Ui;
  frame: var TabsFrame;
  id: Id;
  label: string;
  select, closable: bool;
  class: openArray[Class] = []
): Handle =
  let classes = withClass(tabClass, class)
  let peeked = ui.peekAt(id, classes, [], frame.selected == id)
  frame.claim(id, select or peeked.mouseDown or peeked.clicked)
  ui.openFocusGroup(ui.nodes[frame.strip].id, {horizontal, vertical}, true)
  result = ui.openBox(id, "", classes, [], frame.selected == id)
  ui.closeFocusGroup()
  ui.tabLabel(label, result.checked)
  result.closed = closable and ui.tabClose(result.checked)
  ui.closeBox(result)


proc openTab*(
  ui: var Ui;
  site: Id;
  label: string;
  select, closable: bool;
  class: openArray[Class];
  style: openArray[Property]
): Handle =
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


template tabs*(
  ui: var Ui;
  state: var TabsState;
  orientation: Orientation;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.openTabs(id, state, orientation, class, style)
  body
  ui.closeTabs(state)


template tabs*(ui: var Ui; state: var TabsState; body: untyped): Handle =
  ui.tabs(state, horizontal, [], [], body)


template tabs*(ui: var Ui; state: var TabsState; class: openArray[Class]; body: untyped): Handle =
  ui.tabs(state, horizontal, class, [], body)


template tabs*(
  ui: var Ui;
  state: var TabsState;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  ui.tabs(state, horizontal, class, style, body)


template tabs*(ui: var Ui; state: var TabsState; orientation: Orientation; body: untyped): Handle =
  ui.tabs(state, orientation, [], [], body)


template tab*(
  ui: var Ui;
  label: string;
  select, closable: bool;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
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


{.pop.}

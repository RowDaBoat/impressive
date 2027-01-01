{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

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
import ../core {.all.}
import common {.all.}
import tabbars {.all.}
import dock {.all.}
import windows {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Mouse)
privateAccess(ButtonState)
privateAccess(Bounds)
privateAccess(TabsFrame)
privateAccess(DockNode)
privateAccess(DockFloat)
privateAccess(DockLeaf)
privateAccess(DockDrag)
privateAccess(DockDrop)
privateAccess(DockFrame)
privateAccess(DockWindow)
privateAccess(DockSpaceFrame)

const dockFloatSize = vec2(320, 240)


proc dockFloat*(position, size: Vec2; root: DockNode): DockFloat =
  DockFloat(root: root, window: WindowState(position: position, size: size))


proc dockLayout*(root: DockNode; floats: varargs[DockFloat]): DockLayout =
  DockLayout(root: root, floats: @floats)


proc rootAt(layout: var DockLayout; frame: int): var DockNode =
  if frame == 0:
    return layout.root

  layout.floats[frame - 1].root


proc nameFloats(layout: var DockLayout) =
  var highest = 0

  for float in layout.floats:
    highest = max(highest, float.key)

  for float in layout.floats.mitems:
    if float.key == 0:
      inc highest
      float.key = highest


proc holdPanels(ui: var Ui; window: Handle; root: DockNode; metrics: DockMetrics) =
  let style = ui.nodes[window.node].style
  let least = vec2(root.smallest(horizontal, metrics), root.smallest(vertical, metrics)) + style.insetTotal
  ui.nodes[window.node].style.minWidth = max(style.minWidth.pixelsOr(0), least.x).pixels
  ui.nodes[window.node].style.minHeight = max(style.minHeight.pixelsOr(0), least.y).pixels


proc openTree(ui: var Ui; frame: var DockFrame; root: var DockNode; metrics: DockMetrics) =
  root.sanitize()
  root.prune()
  ui.openNode(frame, root, @[], sizing(@[], 1, horizontal), metrics)


proc dragFloat(ui: var Ui; frame: DockFrame; index: int; id: Id; state: var WindowState; movable: bool) =
  let drag = DockDrag(frame: index, group: true, window: id)

  for leaf in frame.leaves:
    if movable and not leaf.gap:
      ui.drag(state, leaf.strip)
      ui.dragOverDock(drag, leaf.strip)


proc openFloat(ui: var Ui; float: var DockFloat; index: int; metrics: DockMetrics) =
  let id = ui.scopedId(hash((hash("dockFloat"), float.key)))

  if float.window.size == vec2(0, 0):
    float.window.size = dockFloatSize

  ui.bringToFront(float.window, id)
  let frame = ui.openWindowFrame(id, float.window, false)
  let window = ui.openBox(
    ui.scopedId(hash("window")),
    "",
    [windowClass, dockFloatClass],
    @[overflow clip] & float.window.sizeProperties,
    false,
    id == ui.frontWindow
  )
  ui.nodes[window.node].style.resolveOnScreen(ui.size)
  ui.holdPanels(window, float.root, metrics)
  let style = ui.nodes[window.node].style
  ui.styleLayer(frame, style)
  ui.resizeWindow(float.window, frame, style)
  ui.applySize(window, float.window)
  ui.fitScreen(window)

  var tree = DockFrame(window: frame.node)
  tree.root = ui.boxAt(hash("dock"), "", [dockSpaceClass], [grow 1, shrink 1, minWidth 0, minHeight 0])
  tree.id = tree.root.id
  ui.openTree(tree, float.root, metrics)
  ui.openGrips(tree, float.root, metrics)
  ui.closeBox(tree.root)
  ui.closeBox(window)
  ui.dragFloat(tree, index, id, float.window, style.movable)
  ui.keepOnScreen(float.window, id)
  ui.pin(frame, float.window, style)
  ui.closeBox(frame)
  ui.dockSpaces[^1].frames.add tree
  ui.dockSpaces[^1].windows.add DockWindow(id: id, node: frame.node, frame: index, state: float.window)


proc openDockSpace*(ui: var Ui; site: Id; layout: var DockLayout; class: openArray[Class]; style: openArray[Property]) =
  let left = ui.mouse.buttons[MouseButton.left]

  if not ui.mouse.shift or not (left.down or left.released):
    ui.floatLatch = false

  var frame = DockFrame()
  frame.root = ui.boxAt(site, "", withClass(dockSpaceClass, class), style)
  frame.id = frame.root.id
  ui.dockPresent[frame.id] = initHashSet[string]()

  let area = ui.previousBounds.getOrDefault(frame.id).size
  let metrics = ui.dockMetrics
  ui.openTree(frame, layout.root, metrics)
  ui.openEdges(frame, layout.root, area, metrics)
  ui.openGrips(frame, layout.root, metrics)
  ui.dockSpaces.add DockSpaceFrame(id: frame.id, frames: @[frame])
  layout.nameFloats()

  for index, float in layout.floats.mpairs:
    ui.openFloat(float, index + 1, metrics)


proc hideFloat(ui: var Ui; frame: DockFrame) =
  for node in [frame.window, ui.nodes[frame.root.node].parent]:
    ui.nodes[node].style = ComputedStyle(horizontalOverflow: clip, verticalOverflow: clip)
    ui.nodes[node].grip = 0

  ui.nodes[frame.window].window = false


proc settleFrame(ui: var Ui; frame: var DockFrame; root: var DockNode) =
  frame.markVacant(root, @[])
  ui.collapse(frame, root, @[])
  ui.unpaintEmpty(frame)

  if frame.window > 0 and root.vacant:
    ui.hideFloat(frame)

  for leaf in frame.leaves.mitems:
    ui.settle(leaf, root)


proc changeFrame(ui: var Ui; frame: DockFrame; root: var DockNode) =
  for change in frame.gapChanges:
    ui.changeGap(root, frame, change)

  if frame.pulled:
    ui.movePulled(root, frame)

  for join in frame.joins:
    ui.applyJoin(root, frame, join)


proc covers(ui: var Ui; window: DockWindow): bool =
  let bounds = ui.previousBounds.getOrDefault(windowBoxId(window.id))
  ui.enterFrame(window.node)
  result = ui.mouse.position.inside(bounds.position, bounds.size)
  ui.leaveFrame(window.node)


proc windowUnder(ui: var Ui; space: DockSpaceFrame): int =
  result = -1

  for index, window in space.windows:
    let above = result < 0 or window.state.order >= space.windows[result].state.order

    if above and window.id != space.drag.window and ui.covers(window):
      result = index


proc windowDrop(ui: Ui; window: DockWindow): DockDrop =
  let title = ui.previousBounds.getOrDefault(windowTitleId(window.id))
  let box = ui.previousBounds.getOrDefault(windowBoxId(window.id))
  let overTitle = ui.mouse.position.inside(title.position, title.size)
  result = DockDrop(found: true, edge: centerDrop, index: 1, position: box.position, size: box.size)

  if overTitle or window.state.collapsed:
    return

  result.edge = ui.mouse.position.halfEdge(box)
  (result.position, result.size) = preview(box.position, box.size, result.edge, 0.5)


proc frameDrop(ui: Ui; space: DockSpaceFrame; frame: int): DockDrop =
  let own = frame == space.drag.frame and not space.drag.group
  result = ui.dropAt(space.frames[frame], if own: space.drag.leaf else: -1)
  result.frame = frame


proc findDrop(ui: var Ui; space: DockSpaceFrame): DockDrop =
  if not space.drag.active:
    return

  let under = ui.windowUnder(space)

  if under < 0:
    result = ui.frameDrop(space, 0)
    result.window = -1
    return

  let window = space.windows[under]
  ui.enterFrame(window.node)
  result = if window.frame > 0: ui.frameDrop(space, window.frame) else: ui.windowDrop(window)
  result.window = under
  ui.leaveFrame(window.node)


proc dockOverlay(ui: var Ui; space, root: Id; class: Class; position, size: Vec2) =
  let origin = ui.previousBounds.getOrDefault(root).position
  var handle = Handle(id: hash((space, hash("preview"))))
  let computed = ui.computeStyle(handle, [class], [], [width(size.x), height(size.y)], {})
  handle.node = ui.openFloating(handle, [class], computed)
  let start = Handle(id: root).anchor(vec2(0, 0), position - origin)
  ui.nodes[handle.node].placement = placement(start, vec2(0, 0), pinned = true)
  ui.closeBox(handle)


proc showGhost(ui: var Ui; space: DockSpaceFrame) =
  if space.ghost.len == 0:
    return

  let root = ui.previousBounds.getOrDefault(space.id).position
  let class = [tabClass, dockTabClass, dockGhostClass]
  var handle = Handle(id: hash((space.id, hash("ghost"))), checked: true)
  let computed = ui.computeStyle(handle, class, [], [], {})
  handle.node = ui.openFloating(handle, class, computed)
  ui.nodes[handle.node].placement = placement(
    Handle(id: space.id).anchor(vec2(0, 0), ui.mouse.position + dockGhostOffset - root),
    vec2(0, 0),
    pinned = true
  )
  ui.tabLabel(space.ghost, true)
  ui.closeBox(handle)


proc showTarget(ui: var Ui; space: DockSpaceFrame; drop: DockDrop) =
  let class = if drop.insertion: dockMarkerClass else: dockTargetClass

  if drop.window < 0:
    ui.dockOverlay(space.id, space.id, class, drop.position, drop.size)
    return

  let window = space.windows[drop.window]
  ui.stack.add window.node
  ui.enterFrame(window.node)
  ui.dockOverlay(space.id, windowBoxId(window.id), class, drop.position, drop.size)
  ui.leaveFrame(window.node)
  ui.stack.setLen(ui.stack.len - 1)


proc newFloat(ui: Ui; window: DockWindow): DockFloat =
  result = DockFloat(root: dockTabs(window.title), window: window.state)
  result.root.active = window.title
  result.window.collapsed = false
  result.window.scroll = vec2(0, 0)

  if result.window.size == vec2(0, 0):
    result.window.size = ui.previousBounds.getOrDefault(windowBoxId(window.id)).size


proc dragged(layout: var DockLayout; drag: DockDrag): DockNode =
  if drag.group:
    result = layout.rootAt(drag.frame)
    layout.rootAt(drag.frame) = DockNode(kind: dockTabsKind)
    return

  if drag.frame >= 0:
    layout.rootAt(drag.frame).remove(drag.key)

  DockNode(kind: dockTabsKind, tabs: @[drag.key], active: drag.key)


proc dock(ui: Ui; layout: var DockLayout; space: DockSpaceFrame; drop: DockDrop) =
  let fresh = layout.dragged(space.drag)
  let share = if drop.root: dockRootShare else: 0.5'f32
  var frame = drop.frame

  if drop.window >= 0 and frame == 0:
    layout.floats.add ui.newFloat(space.windows[drop.window])
    frame = layout.floats.len

  if frame > 0:
    layout.floats[frame - 1].window.order = ui.topOrder + 1

  let path = if drop.root: @[] else: drop.path
  layout.rootAt(frame).nodeAt(path).insert(fresh, drop.edge, drop.index, share)


proc releaseFloats(ui: var Ui; layout: var DockLayout) =
  for index in countdown(layout.floats.high, 0):
    var keys: seq[string]
    layout.floats[index].root.dockedKeys(keys)

    if keys.len == 1:
      ui.dockReleased[keys[0]] = layout.floats[index].window

    if keys.len <= 1:
      layout.floats.delete(index)


proc closeDockSpace*(ui: var Ui; layout: var DockLayout): Handle {.discardable.} =
  var space = ui.dockSpaces.pop()

  for index, frame in space.frames.mpairs:
    ui.enterFrame(frame.window)
    ui.settleFrame(frame, layout.rootAt(index))
    ui.changeFrame(frame, layout.rootAt(index))
    ui.leaveFrame(frame.window)

  let drop = ui.findDrop(space)
  ui.showGhost(space)

  if drop.found and not space.drag.released:
    ui.showTarget(space, drop)
  elif drop.found:
    ui.dock(layout, space, drop)

  for index in 0 .. space.frames.high:
    for key in space.frames[index].undocked:
      layout.rootAt(index).remove(key)

  let present = ui.dockPresent.getOrDefault(space.id)

  for index in 0 .. layout.floats.len:
    layout.rootAt(index).dropAbsent(present)
    layout.rootAt(index).prune()

  ui.releaseFloats(layout)
  ui.closeBox(space.frames[0].root)


template dockSpace*(
  ui: var Ui;
  layout: var DockLayout;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.openDockSpace(id, layout, class, style)
  body
  ui.closeDockSpace(layout)


template dockSpace*(ui: var Ui; layout: var DockLayout; body: untyped): Handle =
  ui.dockSpace(layout, [], [], body)


template dockSpace*(ui: var Ui; layout: var DockLayout; class: openArray[Class]; body: untyped): Handle =
  ui.dockSpace(layout, class, [], body)


template dockSpace*(ui: var Ui; layout: var DockLayout; style: openArray[Property]; body: untyped): Handle =
  ui.dockSpace(layout, [], style, body)


{.pop.}

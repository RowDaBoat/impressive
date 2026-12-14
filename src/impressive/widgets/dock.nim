import std/hashes
import std/tables
import std/importutils
import vmath
import ../style
import ../core {.all.}
import common {.all.}
import tabbars {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Mouse)
privateAccess(ButtonState)
privateAccess(TabsFrame)
privateAccess(DockLeaf)
privateAccess(DockDrop)
privateAccess(DockFrame)
privateAccess(Bounds)

const
  dockBasis = 1'f32
  dockMarker = 24'f32
  dockMarkerGap = 4'f32
  dockRootInset = 8'f32
  dockRootShare = 0.3'f32
  dockUndockReach = 8'f32
  dockDragSlop = 4'f32

type
  DockMetrics = object
    leaf: Vec2
    thickness: Vec2

  DockedTab = object
    shown: bool
    closed: bool
    undocked: bool
    grab: Vec2
    size: Vec2


proc dockTabs*(tabs: varargs[string]): DockNode =
  DockNode(kind: dockTabsKind, tabs: @tabs)


proc dockCentral*(tabs: varargs[string]): DockNode =
  DockNode(kind: dockTabsKind, tabs: @tabs, central: true)


proc dockSplit*(orientation: Orientation; ratio: float32; first, second: DockNode): DockNode =
  DockNode(kind: dockSplitKind, orientation: orientation, ratio: ratio, children: @[first, second])


proc dockLayout*(root: DockNode): DockLayout =
  DockLayout(root: root)


proc tabId(frame: Id; key: string): Id =
  hash((frame, hash("tab"), hash(key)))


proc nodeAt(node: var DockNode; path: seq[int]): var DockNode =
  if path.len == 0:
    return node

  node.children[path[0]].nodeAt(path[1 .. ^1])


proc sanitize(node: var DockNode) =
  if node.kind == dockTabsKind:
    return

  if node.children.len == 0:
    node = DockNode(kind: dockTabsKind)
    return

  if node.children.len == 1:
    let only = node.children[0]
    node = only
    node.sanitize()
    return

  node.children.setLen(2)
  node.ratio = clamp(node.ratio, 0, 1)

  for child in node.children.mitems:
    child.sanitize()


proc hasCentral(node: DockNode): bool =
  if node.kind == dockTabsKind:
    return node.central

  node.children[0].hasCentral or node.children[1].hasCentral


proc markCentral(node: var DockNode) =
  if node.kind == dockTabsKind:
    node.central = true
    return

  node.children[0].markCentral()


proc styleOf(ui: var Ui; class: openArray[Class]): ComputedStyle =
  var probe = Handle()
  ui.computeStyle(probe, class, [], [], {})


proc dockMetrics(ui: var Ui): DockMetrics =
  let leaf = ui.styleOf([tabsClass, dockLeafClass])
  let across = ui.styleOf([dockSplitterClass])
  let down = ui.styleOf([dockSplitterClass, widgetVerticalClass])
  DockMetrics(leaf: vec2(leaf.minWidth, leaf.minHeight), thickness: vec2(across.width, down.height))


proc minimum(node: DockNode; orientation: Orientation; metrics: DockMetrics): float32 =
  if node.kind == dockTabsKind:
    return metrics.leaf.along(orientation)

  let first = node.children[0].minimum(orientation, metrics)
  let second = node.children[1].minimum(orientation, metrics)

  if node.orientation == orientation:
    return first + second + metrics.thickness.along(orientation)

  max(first, second)


proc splitCursor(orientation: Orientation): MouseCursor =
  if orientation == horizontal:
    return horizontalCursor

  verticalCursor


proc centralSide(node: DockNode): int =
  if node.kind == dockTabsKind:
    return -1

  if node.children[0].hasCentral:
    return 0

  if node.children[1].hasCentral:
    return 1

  -1


proc resizeExtent(node: var DockNode; first, total, thickness: float32; metrics: DockMetrics) =
  let orientation = node.orientation
  let side = node.centralSide
  let fixed = node.children[1 - side]
  let central = node.children[side]
  let wanted = if side == 1: first else: total - thickness - first
  let high = max(total - thickness - central.minimum(orientation, metrics), 0)
  node.extent = clamp(wanted, min(fixed.minimum(orientation, metrics), high), high)


proc resizeSplit(ui: var Ui; node: var DockNode; box, splitter: Id; metrics: DockMetrics) =
  let orientation = node.orientation
  let handle = ui.peekAt(splitter, dockSplitterClass.orientedClasses(orientation, []), [], false)

  if handle.hovered or handle.held:
    ui.mouseCursor = orientation.splitCursor

  if handle.mouseDown:
    ui.grabOffset = ui.mouse.position.along(orientation) - ui.center(splitter, orientation)

  if not handle.held:
    return

  let bounds = ui.previousBounds.getOrDefault(box)
  let thickness = metrics.thickness.along(orientation)
  let free = bounds.size.along(orientation) - thickness - dockBasis * 2

  if free <= 0:
    return

  let first = ui.mouse.position.along(orientation) - ui.grabOffset - bounds.position.along(orientation) - thickness / 2

  if node.centralSide >= 0 and node.extent > 0:
    node.resizeExtent(first, bounds.size.along(orientation), thickness, metrics)
    return

  let low = clamp((node.children[0].minimum(orientation, metrics) - dockBasis) / free, 0, 1)
  let high = clamp(1 - (node.children[1].minimum(orientation, metrics) - dockBasis) / free, low, 1)
  node.ratio = clamp((first - dockBasis) / free, low, high)


proc minimumMain(orientation: Orientation): Property =
  if orientation == horizontal:
    return minWidth(0)

  minHeight(0)


proc sizing(path: seq[int]; share: float32; orientation: Orientation): seq[Property] =
  if path.len == 0:
    return @[grow(1)]

  @[mainSize(orientation, dockBasis), orientation.minimumMain, grow(share)]


proc leafClasses(node: DockNode): seq[Class] =
  result = @[tabsClass, dockLeafClass]

  if node.central:
    result.add dockCentralClass


proc fixedSizing(extent: float32; orientation: Orientation): seq[Property] =
  @[mainSize(orientation, extent), orientation.minimumMain, grow(0), shrink(1)]


proc centralSizing(orientation: Orientation): seq[Property] =
  @[mainSize(orientation, dockBasis), grow(1), shrink(1)]


proc adoptExtent(ui: Ui; node: var DockNode; box: Id; metrics: DockMetrics) =
  let side = node.centralSide

  if side < 0 or node.extent > 0:
    return

  let orientation = node.orientation
  let total = ui.previousBounds.getOrDefault(box).size.along(orientation)
  let free = total - metrics.thickness.along(orientation) - dockBasis * 2

  if free <= 0:
    return

  let share = if side == 0: 1 - node.ratio else: node.ratio
  node.extent = dockBasis + free * share


proc childSizing(node: DockNode; index: int; path: seq[int]): seq[Property] =
  let orientation = node.orientation
  let side = node.centralSide

  if side < 0 or node.extent <= 0:
    let share = if index == 0: node.ratio else: 1 - node.ratio
    return sizing(path & index, share, orientation)

  if index == side:
    return centralSizing(orientation)

  fixedSizing(node.extent, orientation)


proc openLeaf(ui: var Ui; frame: var DockFrame; node: DockNode; path: seq[int]; size: seq[Property]) =
  let box = ui.boxAt(hash((hash("leaf"), path)), "", node.leafClasses, size)
  var leaf = DockLeaf(path: path, box: box.id, keys: node.tabs)

  for key in node.tabs:
    leaf.ids.add tabId(frame.id, key)

  leaf.tabs = TabsFrame(root: box, reorderable: true, orientation: horizontal, previous: leaf.ids)

  if node.active in node.tabs:
    leaf.tabs.selected = tabId(frame.id, node.active)

  let strip = ui.boxAt(hash("strip"), "", [tabStripClass], [])
  leaf.tabs.strip = strip.node
  ui.closeBox(strip)
  leaf.tabs.plainBody = ui.boxAt(hash("panel"), "", [tabPanelClass], [])
  ui.closeBox(leaf.tabs.plainBody)
  ui.closeBox(box)
  frame.leaves.add leaf


proc openNode(ui: var Ui; frame: var DockFrame; node: var DockNode; path: seq[int]; size: seq[Property]; metrics: DockMetrics)


proc openSplit(ui: var Ui; frame: var DockFrame; node: var DockNode; path: seq[int]; size: seq[Property]; metrics: DockMetrics) =
  let orientation = node.orientation
  let box = ui.boxAt(hash((hash("split"), path)), "", dockSplitClass.orientedClasses(orientation, []), size)
  let splitter = hash((box.id, hash("splitter")))
  ui.adoptExtent(node, box.id, metrics)
  ui.resizeSplit(node, box.id, splitter, metrics)
  ui.openNode(frame, node.children[0], path & 0, node.childSizing(0, path), metrics)
  let bar = ui.openBox(splitter, "", dockSplitterClass.orientedClasses(orientation, []), [], false)
  ui.closeBox(bar)
  ui.openNode(frame, node.children[1], path & 1, node.childSizing(1, path), metrics)
  ui.closeBox(box)


proc openNode(ui: var Ui; frame: var DockFrame; node: var DockNode; path: seq[int]; size: seq[Property]; metrics: DockMetrics) =
  if node.kind == dockTabsKind:
    ui.openLeaf(frame, node, path, size)
    return

  ui.openSplit(frame, node, path, size, metrics)


proc openDockSpace*(ui: var Ui; site: Id; layout: var DockLayout; class: openArray[Class]; style: openArray[Property]) =
  var frame = DockFrame()
  frame.root = ui.boxAt(site, "", withClass(dockSpaceClass, class), style)
  frame.id = frame.root.id
  layout.root.sanitize()

  if not layout.root.hasCentral:
    layout.root.markCentral()

  ui.openNode(frame, layout.root, @[], sizing(@[], 1, horizontal), ui.dockMetrics)
  ui.dockFrames.add frame


proc dockedLeaf(ui: Ui; key: string): int =
  if ui.dockFrames.len == 0:
    return -1

  for index, leaf in ui.dockFrames[^1].leaves:
    if key in leaf.keys:
      return index

  -1


proc leftStrip(ui: Ui; leaf: DockLeaf): bool =
  let strip = ui.previousBounds.getOrDefault(ui.nodes[leaf.tabs.strip].id)
  let box = ui.previousBounds.getOrDefault(leaf.box)
  let reach = vec2(dockUndockReach, dockUndockReach)
  let low = vec2(box.position.x, strip.position.y) - reach
  let high = vec2(box.position.x + box.size.x, strip.position.y + strip.size.y) + reach
  let point = ui.mouse.position
  point.x < low.x or point.y < low.y or point.x > high.x or point.y > high.y


proc dockTab(ui: var Ui; index: int; key, title: string): DockedTab =
  var frame = ui.dockFrames.pop()
  var leaf = frame.leaves[index]
  let id = tabId(frame.id, key)
  ui.stack.add leaf.tabs.strip
  var handle = ui.tabButton(leaf.tabs, id, title, false, true, [dockTabClass])
  ui.stack.setLen(ui.stack.len - 1)
  leaf.tabs.track(handle)
  result.closed = handle.closed

  if handle.closed:
    leaf.tabs.dropTab(id)

  if handle.held and ui.leftStrip(leaf):
    result.undocked = true
    result.grab = ui.mouse.position - ui.previousBounds.getOrDefault(id).position
    result.size = ui.previousBounds.getOrDefault(leaf.box).size
    leaf.tabs.dragged = 0
    frame.undocked.add key

  leaf.tabs.showTab(handle)
  result.shown = handle.checked and not result.closed and not result.undocked
  frame.leaves[index] = leaf
  ui.dockFrames.add frame


proc openDockPanel(ui: var Ui; index: int; scope: Id) =
  ui.stack.add ui.dockFrames[^1].leaves[index].tabs.plainBody.node
  ui.scopes.add scope


proc closeDockPanel(ui: var Ui) =
  ui.stack.setLen(ui.stack.len - 1)
  ui.scopes.setLen(ui.scopes.len - 1)


proc inside(point, position, size: Vec2): bool =
  point.x >= position.x and point.y >= position.y and point.x < position.x + size.x and point.y < position.y + size.y


proc leafMarker(center: Vec2; edge: DockEdge): Vec2 =
  let step = dockMarker + dockMarkerGap
  let corner = center - vec2(dockMarker, dockMarker) / 2

  case edge
  of centerDrop: corner
  of leftDrop: corner - vec2(step, 0)
  of rightDrop: corner + vec2(step, 0)
  of topDrop: corner - vec2(0, step)
  of bottomDrop: corner + vec2(0, step)


proc rootMarker(bounds: Bounds; edge: DockEdge): Vec2 =
  let center = bounds.position + bounds.size / 2 - vec2(dockMarker, dockMarker) / 2
  let low = bounds.position + vec2(dockRootInset, dockRootInset)
  let high = bounds.position + bounds.size - vec2(dockRootInset, dockRootInset) - vec2(dockMarker, dockMarker)

  case edge
  of centerDrop: center
  of leftDrop: vec2(low.x, center.y)
  of rightDrop: vec2(high.x, center.y)
  of topDrop: vec2(center.x, low.y)
  of bottomDrop: vec2(center.x, high.y)


proc preview(position, size: Vec2; edge: DockEdge; share: float32): tuple[position, size: Vec2] =
  case edge
  of centerDrop: (position, size)
  of leftDrop: (position, vec2(size.x * share, size.y))
  of rightDrop: (position + vec2(size.x * (1 - share), 0), vec2(size.x * share, size.y))
  of topDrop: (position, vec2(size.x, size.y * share))
  of bottomDrop: (position + vec2(0, size.y * (1 - share)), vec2(size.x, size.y * share))


proc hoveredLeaf(ui: Ui; frame: DockFrame; drop: var DockDrop) =
  for leaf in frame.leaves:
    let bounds = ui.previousBounds.getOrDefault(leaf.box)

    if ui.mouse.position.inside(bounds.position, bounds.size):
      drop.hovering = true
      drop.path = leaf.path
      drop.leafPosition = bounds.position
      drop.leafSize = bounds.size
      return


proc rootDrop(ui: Ui; frame: DockFrame; drop: var DockDrop) =
  let bounds = ui.previousBounds.getOrDefault(frame.root.id)

  for edge in leftDrop .. bottomDrop:
    if ui.mouse.position.inside(bounds.rootMarker(edge), vec2(dockMarker, dockMarker)):
      drop.found = true
      drop.root = true
      drop.edge = edge
      (drop.position, drop.size) = preview(bounds.position, bounds.size, edge, dockRootShare)
      return


proc leafDrop(ui: Ui; drop: var DockDrop) =
  if not drop.hovering:
    return

  let center = drop.leafPosition + drop.leafSize / 2

  for edge in DockEdge:
    if ui.mouse.position.inside(center.leafMarker(edge), vec2(dockMarker, dockMarker)):
      drop.found = true
      drop.edge = edge
      (drop.position, drop.size) = preview(drop.leafPosition, drop.leafSize, edge, 0.5)
      return


proc dropAt(ui: Ui; frame: DockFrame; key: string): DockDrop =
  result = DockDrop(dragging: true, key: key)
  ui.hoveredLeaf(frame, result)
  ui.rootDrop(frame, result)

  if not result.found:
    ui.leafDrop(result)


proc moved(ui: Ui): bool =
  let button = ui.mouse.buttons[MouseButton.left]
  length(ui.mouse.position - button.pressPosition) > dockDragSlop


proc dragOverDock(ui: var Ui; key: string; title: Handle) =
  if ui.dockFrames.len == 0 or not ui.moved:
    return

  let released = ui.activeIds[MouseButton.left] == title.id and ui.mouse.buttons[MouseButton.left].released

  if not title.held and not released:
    return

  let drop = ui.dropAt(ui.dockFrames[^1], key)

  if title.held:
    ui.dockFrames[^1].target = drop

  if released and drop.found:
    ui.dockFrames[^1].dropped = drop


proc dockOverlay(ui: var Ui; frame: DockFrame; site: Hash; class: Class; position, size: Vec2; checked: bool) =
  let root = ui.previousBounds.getOrDefault(frame.root.id).position
  var handle = Handle(id: hash((frame.id, site)), checked: checked)
  let computed = ui.computeStyle(handle, [class], [], [width(size.x), height(size.y)], {})
  handle.node = ui.openFloating(handle, [class], computed)
  ui.nodes[handle.node].placement = placement(frame.root.anchor(vec2(0, 0), position - root), vec2(0, 0))
  ui.closeBox(handle)


proc showTargets(ui: var Ui; frame: DockFrame) =
  let drop = frame.target

  if not drop.dragging:
    return

  if drop.found:
    ui.dockOverlay(frame, hash("preview"), dockTargetClass, drop.position, drop.size, false)

  let bounds = ui.previousBounds.getOrDefault(frame.root.id)
  let size = vec2(dockMarker, dockMarker)

  for edge in leftDrop .. bottomDrop:
    let hovered = drop.found and drop.root and drop.edge == edge
    ui.dockOverlay(frame, hash(("root", edge)), dockMarkerClass, bounds.rootMarker(edge), size, hovered)

  if not drop.hovering:
    return

  let center = drop.leafPosition + drop.leafSize / 2

  for edge in DockEdge:
    let hovered = drop.found and not drop.root and drop.edge == edge
    ui.dockOverlay(frame, hash(("leaf", edge)), dockMarkerClass, center.leafMarker(edge), size, hovered)


proc settle(ui: var Ui; leaf: var DockLeaf; layout: var DockLayout) =
  if leaf.tabs.seen.len == 0:
    return

  var order = leaf.tabs.mergedOrder
  ui.dragTab(order, leaf.tabs)
  ui.relink(leaf.tabs, order)
  var node = addr layout.root.nodeAt(leaf.path)
  var next = 0

  for index, id in leaf.ids:
    if id in leaf.tabs.seen:
      node.tabs[index] = leaf.keys[leaf.ids.find(order[next])]
      inc next

  let active = leaf.tabs.settled

  if active in leaf.ids:
    node.active = leaf.keys[leaf.ids.find(active)]


proc insert(node: var DockNode; key: string; edge: DockEdge; share, extent: float32) =
  let fresh = DockNode(kind: dockTabsKind, tabs: @[key], active: key)

  if node.kind == dockTabsKind and node.tabs.len == 0 and not node.central:
    node = fresh
    return

  if edge == centerDrop and node.kind == dockTabsKind:
    node.tabs.add key
    node.active = key
    return

  let old = node
  let orientation = if edge in {leftDrop, rightDrop}: horizontal else: vertical

  if edge in {leftDrop, topDrop}:
    node = dockSplit(orientation, share, fresh, old)
  else:
    node = dockSplit(orientation, 1 - share, old, fresh)

  node.extent = extent


proc dock(layout: var DockLayout; drop: DockDrop) =
  let orientation = if drop.edge in {leftDrop, rightDrop}: horizontal else: vertical
  let extent = drop.size.along(orientation)

  if drop.root:
    layout.root.insert(drop.key, drop.edge, dockRootShare, extent)
    return

  layout.root.nodeAt(drop.path).insert(drop.key, drop.edge, 0.5, extent)


proc remove(node: var DockNode; key: string) =
  if node.kind == dockSplitKind:
    for child in node.children.mitems:
      child.remove(key)

    return

  let index = node.tabs.find(key)

  if index < 0:
    return

  node.tabs.delete(index)

  if node.active == key:
    node.active = if node.tabs.len > 0: node.tabs[min(index, node.tabs.high)] else: ""


proc empty(node: DockNode): bool =
  node.kind == dockTabsKind and node.tabs.len == 0 and not node.central


proc prune(node: var DockNode) =
  if node.kind == dockTabsKind:
    return

  for child in node.children.mitems:
    child.prune()

  if node.children[0].empty:
    let kept = node.children[1]
    node = kept
    return

  if node.children[1].empty:
    let kept = node.children[0]
    node = kept


proc closeDockSpace*(ui: var Ui; layout: var DockLayout): Handle {.discardable.} =
  var frame = ui.dockFrames.pop()

  for leaf in frame.leaves.mitems:
    ui.settle(leaf, layout)

  ui.showTargets(frame)

  if frame.dropped.found:
    layout.dock(frame.dropped)

  for key in frame.undocked:
    layout.root.remove(key)

  layout.root.prune()
  ui.closeBox(frame.root)


template dockSpace*(ui: var Ui; layout: var DockLayout; class: openArray[Class]; style: openArray[Property]; body: untyped): Handle =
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

{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/options
import std/sets
import std/tables
import std/importutils
import vmath
import chroma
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
  dockEdgeBand = 24'f32
  dockInsertWidth = 4'f32
  dockGhostOffset = vec2(14, 10)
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


proc dockLayout*(root: DockNode; central = true): DockLayout =
  DockLayout(root: root, central: central)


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


proc unmarkCentral(node: var DockNode) =
  node.central = false

  for child in node.children.mitems:
    child.unmarkCentral()


proc styleOf(ui: var Ui; class: openArray[Class]): ComputedStyle =
  var probe = Handle()
  ui.computeStyle(probe, class, [], [], {})


proc dockMetrics(ui: var Ui): DockMetrics =
  let leaf = ui.styleOf([tabsClass, dockLeafClass])
  let across = ui.styleOf([dockSplitterClass])
  let down = ui.styleOf([dockSplitterClass, widgetVerticalClass])
  DockMetrics(
    leaf: vec2(leaf.minWidth.pixelsOr(0), leaf.minHeight.pixelsOr(0)),
    thickness: vec2(across.width.pixelsOr(0), down.height.pixelsOr(0))
  )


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

  @[mainSize(orientation, dockBasis.pixels), orientation.minimumMain, grow(share)]


proc leafClasses(node: DockNode): seq[Class] =
  result = @[tabsClass, dockLeafClass]

  if node.central:
    result.add dockCentralClass


proc fixedSizing(extent: float32; orientation: Orientation): seq[Property] =
  @[mainSize(orientation, extent.pixels), orientation.minimumMain, grow(0), shrink(1)]


proc centralSizing(orientation: Orientation): seq[Property] =
  @[mainSize(orientation, dockBasis.pixels), grow(1), shrink(1)]


proc adoptExtent(node: var DockNode; area: Vec2; metrics: DockMetrics) =
  let side = node.centralSide

  if side < 0 or node.extent > 0:
    return

  let orientation = node.orientation
  let total = area.along(orientation)
  let free = total - metrics.thickness.along(orientation) - dockBasis * 2

  if free <= 0:
    return

  let share = if side == 0: 1 - node.ratio else: node.ratio
  node.extent = dockBasis + free * share


proc childArea(node: DockNode; index: int; area: Vec2; metrics: DockMetrics): Vec2 =
  let orientation = node.orientation
  let side = node.centralSide
  let total = area.along(orientation)
  let thickness = metrics.thickness.along(orientation)
  let free = total - thickness - dockBasis * 2
  var main = dockBasis + free * (if index == 0: node.ratio else: 1 - node.ratio)

  if side >= 0 and node.extent > 0:
    main = if index == side: total - thickness - node.extent else: node.extent

  result = area
  result[ord(orientation)] = max(main, 0)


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
  frame.boxes[path] = box.node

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


proc openNode(
  ui: var Ui;
  frame: var DockFrame;
  node: var DockNode;
  path: seq[int];
  size: seq[Property];
  area: Vec2;
  metrics: DockMetrics
)


proc openSplit(
  ui: var Ui;
  frame: var DockFrame;
  node: var DockNode;
  path: seq[int];
  size: seq[Property];
  area: Vec2;
  metrics: DockMetrics
) =
  let orientation = node.orientation
  let box = ui.boxAt(hash((hash("split"), path)), "", dockSplitClass.orientedClasses(orientation, []), size)
  let splitter = hash((box.id, hash("splitter")))
  node.adoptExtent(area, metrics)
  ui.resizeSplit(node, box.id, splitter, metrics)
  ui.openNode(frame, node.children[0], path & 0, node.childSizing(0, path), node.childArea(0, area, metrics), metrics)
  let bar = ui.openBox(splitter, "", dockSplitterClass.orientedClasses(orientation, []), [], false)
  ui.closeBox(bar)
  frame.boxes[path] = box.node
  frame.splitters[path] = bar.node
  ui.openNode(frame, node.children[1], path & 1, node.childSizing(1, path), node.childArea(1, area, metrics), metrics)
  ui.closeBox(box)


proc openNode(
  ui: var Ui;
  frame: var DockFrame;
  node: var DockNode;
  path: seq[int];
  size: seq[Property];
  area: Vec2;
  metrics: DockMetrics
) =
  if node.kind == dockTabsKind:
    ui.openLeaf(frame, node, path, size)
    return

  ui.openSplit(frame, node, path, size, area, metrics)


proc prune(node: var DockNode)


proc applyCentral(layout: var DockLayout) =
  if not layout.central:
    layout.root.unmarkCentral()
    layout.root.prune()
    return

  if not layout.root.hasCentral:
    layout.root.markCentral()


proc openDockSpace*(ui: var Ui; site: Id; layout: var DockLayout; class: openArray[Class]; style: openArray[Property]) =
  let left = ui.mouse.buttons[MouseButton.left]

  if not ui.mouse.shift or not (left.down or left.released):
    ui.floatLatch = false

  var frame = DockFrame()
  frame.root = ui.boxAt(site, "", withClass(dockSpaceClass, class), style)
  frame.id = frame.root.id
  ui.dockPresent[frame.id] = initHashSet[string]()
  layout.root.sanitize()
  layout.applyCentral()

  let area = ui.previousBounds.getOrDefault(frame.id).size
  ui.openNode(frame, layout.root, @[], sizing(@[], 1, horizontal), area, ui.dockMetrics)
  ui.dockFrames.add frame


proc presentInDock(ui: var Ui; key: string) =
  if ui.dockFrames.len == 0:
    return

  ui.dockPresent.mgetOrPut(ui.dockFrames[^1].id, initHashSet[string]()).incl key


proc dockedKeys(node: DockNode; keys: var seq[string]) =
  if node.kind == dockTabsKind:
    keys.add node.tabs
    return

  for child in node.children:
    child.dockedKeys(keys)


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


proc openDockPanel(ui: var Ui; index: int; scope: Id) =
  ui.stack.add ui.dockFrames[^1].leaves[index].tabs.plainBody.node
  ui.scopes.add scope


proc closeDockPanel(ui: var Ui) =
  ui.stack.setLen(ui.stack.len - 1)
  ui.scopes.setLen(ui.scopes.len - 1)


proc inside(point, position, size: Vec2): bool =
  point.x >= position.x and point.y >= position.y and point.x < position.x + size.x and point.y < position.y + size.y


proc preview(position, size: Vec2; edge: DockEdge; share: float32): tuple[position, size: Vec2] =
  case edge
  of centerDrop: (position, size)
  of leftDrop: (position, vec2(size.x * share, size.y))
  of rightDrop: (position + vec2(size.x * (1 - share), 0), vec2(size.x * share, size.y))
  of topDrop: (position, vec2(size.x, size.y * share))
  of bottomDrop: (position + vec2(0, size.y * (1 - share)), vec2(size.x, size.y * share))


proc borderDistance(point: Vec2; bounds: Bounds; edge: DockEdge): float32 =
  case edge
  of leftDrop: point.x - bounds.position.x
  of topDrop: point.y - bounds.position.y
  of rightDrop: bounds.position.x + bounds.size.x - point.x
  of bottomDrop: bounds.position.y + bounds.size.y - point.y
  of centerDrop: Inf


proc halfEdge(point: Vec2; bounds: Bounds): DockEdge =
  let offset = (point - bounds.position) / bounds.size - vec2(0.5, 0.5)

  if abs(offset.x) > abs(offset.y):
    return if offset.x < 0: leftDrop else: rightDrop

  if offset.y < 0: topDrop else: bottomDrop


proc rootDrop(ui: Ui; frame: DockFrame; drop: var DockDrop) =
  let bounds = ui.previousBounds.getOrDefault(frame.root.id)
  let point = ui.mouse.position

  if not point.inside(bounds.position, bounds.size):
    return

  var nearest = dockEdgeBand

  for edge in leftDrop .. bottomDrop:
    let distance = point.borderDistance(bounds, edge)

    if distance < nearest:
      nearest = distance
      drop.found = true
      drop.root = true
      drop.edge = edge

  if drop.found:
    (drop.position, drop.size) = preview(bounds.position, bounds.size, drop.edge, dockRootShare)


proc shownTabs(ui: Ui; leaf: DockLeaf): seq[tuple[index: int; bounds: Bounds]] =
  for index, id in leaf.ids:
    let bounds = ui.previousBounds.getOrDefault(id)

    if bounds.size.x > 0:
      result.add (index, bounds)


proc insertion(
  ui: Ui;
  leaf: DockLeaf;
  tabs: seq[tuple[index: int; bounds: Bounds]];
  strip: Bounds;
  drop: var DockDrop
) =
  let gap = ui.nodes[leaf.tabs.strip].style.gap
  let last = tabs[^1].bounds
  var x = last.position.x + last.size.x + gap / 2
  drop.index = leaf.keys.len

  for tab in tabs:
    if ui.mouse.position.x < tab.bounds.position.x + tab.bounds.size.x / 2:
      drop.index = tab.index
      x = tab.bounds.position.x - gap / 2
      break

  drop.found = true
  drop.insertion = true
  drop.edge = centerDrop
  drop.position = vec2(x - dockInsertWidth / 2, strip.position.y)
  drop.size = vec2(dockInsertWidth, strip.size.y)


proc leafUnder(ui: Ui; frame: DockFrame): int =
  for index, leaf in frame.leaves:
    let bounds = ui.previousBounds.getOrDefault(leaf.box)

    if ui.mouse.position.inside(bounds.position, bounds.size):
      return index

  -1


proc overTabs(ui: Ui; tabs: seq[tuple[index: int; bounds: Bounds]]; strip: Bounds): bool =
  if tabs.len == 0:
    return false

  let point = ui.mouse.position
  let last = tabs[^1].bounds
  point.y >= strip.position.y and point.y < strip.position.y + strip.size.y and
    point.x < last.position.x + last.size.x + dockEdgeBand


proc leafDrop(ui: Ui; leaf: DockLeaf; own: bool; tabs: seq[tuple[index: int; bounds: Bounds]]; drop: var DockDrop) =
  let bounds = ui.previousBounds.getOrDefault(leaf.box)
  drop.path = leaf.path

  if tabs.len == 0:
    drop.found = true
    drop.edge = centerDrop
    drop.index = leaf.keys.len
    (drop.position, drop.size) = (bounds.position, bounds.size)
    return

  if own and leaf.keys.len <= 1:
    return

  drop.found = true
  drop.edge = ui.mouse.position.halfEdge(bounds)
  (drop.position, drop.size) = preview(bounds.position, bounds.size, drop.edge, 0.5)


proc tabStripDrop(
  ui: Ui;
  leaf: DockLeaf;
  tabs: seq[tuple[index: int; bounds: Bounds]];
  own: bool;
  drop: var DockDrop
): bool =
  let strip = ui.previousBounds.getOrDefault(ui.nodes[leaf.tabs.strip].id)

  if not ui.overTabs(tabs, strip):
    return false

  if not own:
    drop.path = leaf.path
    ui.insertion(leaf, tabs, strip, drop)

  true


proc dropAt(ui: Ui; frame: DockFrame; key: string; source: int): DockDrop =
  result = DockDrop(key: key, moving: source >= 0)
  let index = ui.leafUnder(frame)
  var tabs: seq[tuple[index: int; bounds: Bounds]]

  if index >= 0:
    let leaf = frame.leaves[index]
    tabs = ui.shownTabs(leaf)

    if ui.tabStripDrop(leaf, tabs, index == source, result):
      return

  ui.rootDrop(frame, result)

  if result.found or index < 0:
    return

  ui.leafDrop(frame.leaves[index], index == source, tabs, result)


proc moved(ui: Ui): bool =
  let button = ui.mouse.buttons[MouseButton.left]
  length(ui.mouse.position - button.pressPosition) > dockDragSlop


proc shifted(ui: Ui): bool =
  ui.mouse.shift and not ui.floatLatch


proc released(ui: Ui; id: Id): bool =
  ui.activeIds[MouseButton.left] == id and ui.mouse.buttons[MouseButton.left].released


proc dragOverDock(ui: var Ui; key: string; title: Handle) =
  if ui.dockFrames.len == 0 or not ui.shifted or not ui.moved:
    return

  let released = ui.released(title.id)

  if not title.held and not released:
    return

  let drop = ui.dropAt(ui.dockFrames[^1], key, -1)

  if title.held:
    ui.dockFrames[^1].target = drop

  if released and drop.found:
    ui.dockFrames[^1].dropped = drop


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

  let outside = ui.leftStrip(leaf)

  if handle.held and outside and ui.shifted:
    result.undocked = true
    let tab = ui.previousBounds.getOrDefault(id)
    let offset = ui.mouse.position - tab.position
    result.grab = vec2(clamp(offset.x, 0, tab.size.x), clamp(offset.y, 0, tab.size.y))
    result.size = ui.previousBounds.getOrDefault(leaf.box).size
    leaf.tabs.dragged = 0
    frame.undocked.add key
    ui.floatLatch = true
  elif outside and (handle.held or ui.released(id)):
    leaf.tabs.dragged = 0
    let drop = ui.dropAt(frame, key, index)

    if handle.held:
      frame.target = drop
    elif drop.found:
      frame.dropped = drop

  if handle.held and ui.moved and not result.undocked:
    frame.ghost = title

  leaf.tabs.showTab(handle)
  result.shown = handle.checked and not result.closed and not result.undocked
  frame.leaves[index] = leaf
  ui.dockFrames.add frame


proc dockOverlay(ui: var Ui; frame: DockFrame; class: Class; position, size: Vec2) =
  let root = ui.previousBounds.getOrDefault(frame.root.id).position
  var handle = Handle(id: hash((frame.id, hash("preview"))))
  let computed = ui.computeStyle(handle, [class], [], [width(size.x), height(size.y)], {})
  handle.node = ui.openFloating(handle, [class], computed)
  ui.nodes[handle.node].placement = placement(frame.root.anchor(vec2(0, 0), position - root), vec2(0, 0), pinned = true)
  ui.closeBox(handle)


proc showGhost(ui: var Ui; frame: DockFrame) =
  if frame.ghost.len == 0:
    return

  let root = ui.previousBounds.getOrDefault(frame.root.id).position
  let class = [tabClass, dockTabClass, dockGhostClass]
  var handle = Handle(id: hash((frame.id, hash("ghost"))), checked: true)
  let computed = ui.computeStyle(handle, class, [], [], {})
  handle.node = ui.openFloating(handle, class, computed)
  ui.nodes[handle.node].placement = placement(
    frame.root.anchor(vec2(0, 0), ui.mouse.position + dockGhostOffset - root),
    vec2(0, 0),
    pinned = true
  )
  ui.tabLabel(frame.ghost, true)
  ui.closeBox(handle)


proc showTargets(ui: var Ui; frame: DockFrame) =
  ui.showGhost(frame)
  let drop = frame.target

  if not drop.found:
    return

  let class = if drop.insertion: dockMarkerClass else: dockTargetClass
  ui.dockOverlay(frame, class, drop.position, drop.size)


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


proc insert(node: var DockNode; key: string; edge: DockEdge; index: int; share, extent: float32) =
  let fresh = DockNode(kind: dockTabsKind, tabs: @[key], active: key)

  if node.kind == dockTabsKind and node.tabs.len == 0 and not node.central:
    node = fresh
    return

  if edge == centerDrop and node.kind == dockTabsKind:
    node.tabs.insert(key, clamp(index, 0, node.tabs.len))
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
    layout.root.insert(drop.key, drop.edge, 0, dockRootShare, extent)
    return

  layout.root.nodeAt(drop.path).insert(drop.key, drop.edge, drop.index, 0.5, extent)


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


proc dropAbsent(ui: Ui; frame: DockFrame; layout: var DockLayout) =
  let present = ui.dockPresent.getOrDefault(frame.id)
  var keys: seq[string]
  layout.root.dockedKeys(keys)

  for key in keys:
    if key notin present:
      layout.root.remove(key)


proc showsTab(frame: DockFrame; path: seq[int]): bool =
  for leaf in frame.leaves:
    if leaf.path == path:
      return leaf.tabs.seen.len > 0


proc vacant(frame: DockFrame; node: DockNode; path: seq[int]): bool =
  if node.kind == dockTabsKind:
    return not node.central and not frame.showsTab(path)

  frame.vacant(node.children[0], path & 0) and frame.vacant(node.children[1], path & 1)


proc hide(ui: var Ui; node: int) =
  ui.nodes[node].style.width = auto
  ui.nodes[node].style.height = auto
  ui.nodes[node].style.minWidth = auto
  ui.nodes[node].style.minHeight = auto
  ui.nodes[node].style.aspectRatio = none(float32)
  ui.nodes[node].style.grow = 0
  ui.nodes[node].style.horizontalOverflow = fit
  ui.nodes[node].style.verticalOverflow = fit


proc collapse(ui: var Ui; frame: DockFrame; node: DockNode; path: seq[int]) =
  if node.kind == dockTabsKind:
    return

  for index, child in node.children:
    if frame.vacant(child, path & index):
      ui.hide(frame.boxes[path & index])
      ui.hide(frame.splitters[path])
    else:
      ui.collapse(frame, child, path & index)


proc unpaint(ui: var Ui; node: int) =
  ui.nodes[node].style.background = color(0, 0, 0, 0)
  ui.nodes[node].style.backgroundImage = BackgroundImage()
  ui.nodes[node].style.gradient = Gradient()
  ui.nodes[node].style.borderColor = color(0, 0, 0, 0)
  ui.nodes[node].style.outlineColor = color(0, 0, 0, 0)


proc unpaintEmpty(ui: var Ui; frame: DockFrame) =
  for leaf in frame.leaves:
    if leaf.tabs.seen.len == 0:
      ui.unpaint(frame.boxes[leaf.path])
      ui.unpaint(leaf.tabs.strip)
      ui.unpaint(leaf.tabs.plainBody.node)


proc closeDockSpace*(ui: var Ui; layout: var DockLayout): Handle {.discardable.} =
  var frame = ui.dockFrames.pop()
  ui.collapse(frame, layout.root, @[])
  ui.unpaintEmpty(frame)

  for leaf in frame.leaves.mitems:
    ui.settle(leaf, layout)

  ui.showTargets(frame)

  if frame.dropped.found:
    if frame.dropped.moving:
      layout.root.remove(frame.dropped.key)

    layout.dock(frame.dropped)

  for key in frame.undocked:
    layout.root.remove(key)

  ui.dropAbsent(frame, layout)
  layout.root.prune()
  ui.closeBox(frame.root)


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

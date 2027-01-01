{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/algorithm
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
privateAccess(DockBorder)
privateAccess(DockPoint)
privateAccess(DockGapChange)
privateAccess(DockSnap)
privateAccess(DockJoin)
privateAccess(DockGrab)
privateAccess(DockPull)
privateAccess(DockGrip)
privateAccess(DockFrame)
privateAccess(Bounds)
privateAccess(DockNode)

const
  dockBasis = 1'f32
  dockEdgeBand = 24'f32
  dockInsertWidth = 4'f32
  dockGhostOffset = vec2(14, 10)
  dockRootShare = 0.3'f32
  dockUndockReach = 8'f32
  dockDragSlop = 4'f32
  dockGapExtent = 64'f32
  dockGripReach = 5'f32
  dockTouch = 1'f32
  dockSnapReach = 8'f32
  dockCornerReach = 16'f32
  dockGlowFalloff = [1'f32, 0.5, 0.2, 0.05, 0]

type
  DockMetrics = object
    leaf: Vec2
    gap: Vec2
    thickness: Vec2

  DockStretch = tuple[first, last: float32]

  DockColumn = object
    node: DockNode
    length: float32
    kept: bool

  DockPart = object
    node: DockNode
    path: seq[int]
    length: float32

  DockCut = object
    found: bool
    side: int
    content: DockPart
    gap: float32
    beyond: seq[DockPart]

  DockRows = object
    found: bool
    first: DockNode
    second: DockNode

  DockedTab = object
    shown: bool
    closed: bool
    undocked: bool
    grab: Vec2
    size: Vec2


proc dockTabs*(tabs: varargs[string]): DockNode =
  DockNode(kind: dockTabsKind, tabs: @tabs)


proc dockGap*(): DockNode =
  DockNode(kind: dockTabsKind, gap: true)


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


proc styleOf(ui: var Ui; class: openArray[Class]): ComputedStyle =
  var probe = Handle()
  ui.computeStyle(probe, class, [], [], {})


proc dockMetrics(ui: var Ui): DockMetrics =
  let leaf = ui.styleOf([tabsClass, dockLeafClass])
  let across = ui.styleOf([dockSplitterClass])
  let down = ui.styleOf([dockSplitterClass, widgetVerticalClass])
  let gap = ui.styleOf([dockGapClass])
  DockMetrics(
    leaf: vec2(leaf.minWidth.pixelsOr(0), leaf.minHeight.pixelsOr(0)),
    gap: vec2(gap.minWidth.pixelsOr(0), gap.minHeight.pixelsOr(0)),
    thickness: vec2(across.width.pixelsOr(0), down.height.pixelsOr(0))
  )


proc splitCursor(orientation: Orientation): MouseCursor =
  if orientation == horizontal:
    return horizontalCursor

  verticalCursor


proc minimumMain(orientation: Orientation): Property =
  if orientation == horizontal:
    return minWidth(0)

  minHeight(0)


proc sizing(path: seq[int]; share: float32; orientation: Orientation): seq[Property] =
  if path.len == 0:
    return @[grow(1)]

  @[mainSize(orientation, dockBasis.pixels), orientation.minimumMain, grow(share)]


proc leafClasses(node: DockNode): seq[Class] =
  if node.gap:
    return @[dockGapClass]

  @[tabsClass, dockLeafClass]


proc childArea(node: DockNode; index: int; area: Vec2; metrics: DockMetrics): Vec2 =
  let orientation = node.orientation
  let free = area.along(orientation) - metrics.thickness.along(orientation) - dockBasis * 2
  let main = dockBasis + free * (if index == 0: node.ratio else: 1 - node.ratio)
  result = area
  result[ord(orientation)] = max(main, 0)


proc bordersGap(node: DockNode; near: int; orientation: Orientation): bool =
  if node.kind == dockTabsKind:
    return node.gap

  node.orientation == orientation and node.children[near].bordersGap(near, orientation)


proc childLength(node: DockNode; index: int; length: float32; metrics: DockMetrics): float32 =
  node.childArea(index, vec2(length, length), metrics).along(node.orientation)


proc setFirst(node: var DockNode; first, total: float32; metrics: DockMetrics) =
  let free = total - metrics.thickness.along(node.orientation) - dockBasis * 2

  if free > 0:
    node.ratio = clamp((first - dockBasis) / free, 0, 1)


proc gapPart(length: float32): DockPart =
  DockPart(node: dockGap(), length: length)


proc beside(first, second: DockPart; orientation: Orientation; metrics: DockMetrics): DockPart =
  let thickness = metrics.thickness.along(orientation)
  let total = first.length + thickness + second.length

  if first.node.gap and second.node.gap:
    return gapPart(total)

  if first.node.gap and second.node.kind == dockSplitKind and second.node.orientation == orientation and
    second.node.children[0].gap:
    let gap = second.node.childLength(0, second.length, metrics)
    let rest = DockPart(node: second.node.children[1], length: second.length - thickness - gap)
    return gapPart(first.length + thickness + gap).beside(rest, orientation, metrics)

  if second.node.gap and first.node.kind == dockSplitKind and first.node.orientation == orientation and
    first.node.children[1].gap:
    let gap = first.node.childLength(1, first.length, metrics)
    let rest = DockPart(node: first.node.children[0], length: first.length - thickness - gap)
    return rest.beside(gapPart(gap + thickness + second.length), orientation, metrics)

  result = DockPart(node: dockSplit(orientation, 0.5, first.node, second.node), length: total)
  result.node.setFirst(first.length, total, metrics)


proc cutAcross(node: DockNode; orientation: Orientation; at, length, breadth: float32; metrics: DockMetrics): DockRows =
  if node.kind == dockTabsKind:
    return DockRows(found: node.gap, first: node, second: node)

  let smallest = metrics.gap.along(orientation)

  if node.orientation != orientation:
    let widths = [node.childLength(0, breadth, metrics), node.childLength(1, breadth, metrics)]
    let left = node.children[0].cutAcross(orientation, at, length, widths[0], metrics)
    let right = node.children[1].cutAcross(orientation, at, length, widths[1], metrics)
    let firsts = [DockPart(node: left.first, length: widths[0]), DockPart(node: right.first, length: widths[1])]
    let seconds = [DockPart(node: left.second, length: widths[0]), DockPart(node: right.second, length: widths[1])]

    if not left.found or not right.found:
      return

    let above = firsts[0].beside(firsts[1], node.orientation, metrics)
    let below = seconds[0].beside(seconds[1], node.orientation, metrics)
    return DockRows(found: true, first: above.node, second: below.node)

  let thickness = metrics.thickness.along(orientation)
  let first = DockPart(node: node.children[0], length: node.childLength(0, length, metrics))
  let second = DockPart(node: node.children[1], length: node.childLength(1, length, metrics))

  if abs(at - first.length) <= dockTouch * 1.5:
    return DockRows(found: true, first: first.node, second: second.node)

  if at < first.length:
    let rest = first.length - at - thickness
    result = first.node.cutAcross(orientation, at, first.length, breadth, metrics)
    result.found = result.found and rest >= smallest
    result.second = DockPart(node: result.second, length: rest).beside(second, orientation, metrics).node
    return

  let start = at - first.length - thickness
  result = second.node.cutAcross(orientation, start, second.length, breadth, metrics)
  result.found = result.found and start >= smallest
  result.first = first.beside(DockPart(node: result.first, length: start), orientation, metrics).node


proc onlyShown(node: DockNode): int =
  if node.children[0].vacant:
    return 1

  if node.children[1].vacant:
    return 0

  -1


proc resizeNear(
  node: var DockNode;
  near: int;
  orientation: Orientation;
  before, after: float32;
  metrics: DockMetrics
) =
  if node.kind == dockTabsKind or before == after:
    return

  if node.orientation != orientation:
    for child in node.children.mitems:
      child.resizeNear(near, orientation, before, after, metrics)

    return

  let only = node.onlyShown

  if only >= 0:
    node.children[only].resizeNear(near, orientation, before, after, metrics)
    return

  let kept = node.childLength(1 - near, before, metrics)
  let nearBefore = node.childLength(near, before, metrics)
  let nearAfter = max(after - metrics.thickness.along(orientation) - kept, 0)
  node.setFirst(if near == 0: nearAfter else: kept, after, metrics)
  node.children[near].resizeNear(near, orientation, nearBefore, nearAfter, metrics)


proc nearMinimum(node: DockNode; near: int; orientation: Orientation; length: float32; metrics: DockMetrics): float32 =
  if node.vacant:
    return 0

  if node.kind == dockTabsKind:
    return if node.gap: metrics.gap.along(orientation) else: metrics.leaf.along(orientation)

  if node.orientation != orientation:
    let first = node.children[0].nearMinimum(near, orientation, length, metrics)
    let second = node.children[1].nearMinimum(near, orientation, length, metrics)
    return max(first, second)

  let only = node.onlyShown

  if only >= 0:
    return node.children[only].nearMinimum(near, orientation, length, metrics)

  let kept = node.childLength(1 - near, length, metrics)
  let nearLength = node.childLength(near, length, metrics)
  kept + metrics.thickness.along(orientation) + node.children[near].nearMinimum(near, orientation, nearLength, metrics)


proc resizeRatio(node: var DockNode; first, free: float32; minimums: array[2, float32]) =
  let low = clamp((minimums[0] - dockBasis) / free, 0, 1)
  let high = clamp(1 - (minimums[1] - dockBasis) / free, low, 1)
  node.ratio = clamp((first - dockBasis) / free, low, high)


proc resizeChildren(node: var DockNode; first, total: float32; metrics: DockMetrics) =
  let orientation = node.orientation
  let free = total - metrics.thickness.along(orientation) - dockBasis * 2

  if free <= 0:
    return

  var before, minimums: array[2, float32]

  for index in 0 .. 1:
    before[index] = node.childLength(index, total, metrics)
    minimums[index] = node.children[index].nearMinimum(1 - index, orientation, before[index], metrics)

  node.resizeRatio(first, free, minimums)

  for index in 0 .. 1:
    let after = node.childLength(index, total, metrics)
    node.children[index].resizeNear(1 - index, orientation, before[index], after, metrics)


proc snapped(ui: Ui; center: float32): float32 =
  result = center

  if not ui.dockDragged:
    return

  var nearest = dockSnapReach

  for snap in ui.dockSnaps:
    let distance = abs(center - snap.center)

    if distance <= nearest:
      nearest = distance
      result = snap.center


proc moved(ui: Ui): bool =
  let button = ui.mouse.buttons[MouseButton.left]
  length(ui.mouse.position - button.pressPosition) > dockDragSlop


proc pulls(ui: Ui; grip: Id): bool =
  grip != 0 and ui.dockPull.grip == grip and not ui.dockPull.detached


proc pullReach(ui: Ui): float32 =
  let pull = ui.dockPull
  let center = ui.mouse.position.along(pull.change.orientation) - ui.grabOffset
  if pull.change.lit == 0: pull.center - center else: center - pull.center


proc pushes(ui: Ui): bool =
  ui.moved and ui.pullReach < 0


proc heldCenter(ui: Ui; grip: Id; orientation: Orientation): float32 =
  let center = ui.snapped(ui.mouse.position.along(orientation) - ui.grabOffset)

  if not ui.pulls(grip):
    return center

  let line = ui.dockPull.center

  if not ui.pushes:
    return line

  if ui.dockPull.change.lit == 0: max(center, line) else: min(center, line)


proc resizeSplit(ui: var Ui; node: var DockNode; handle: Handle; box, splitter: Id; metrics: DockMetrics) =
  let orientation = node.orientation

  if handle.mouseDown:
    ui.grabOffset = ui.mouse.position.along(orientation) - ui.center(splitter, orientation)
    ui.dockSnaps.setLen(0)
    ui.dockPull = DockPull()

  if not handle.held or ui.dockPressed.separates:
    return

  let bounds = ui.previousBounds.getOrDefault(box)
  let thickness = metrics.thickness.along(orientation)
  let center = ui.heldCenter(handle.id, orientation)
  let first = center - bounds.position.along(orientation) - thickness / 2
  node.resizeChildren(first, bounds.size.along(orientation), metrics)


proc doubleClicked(ui: Ui; handle: Handle): bool =
  handle.clicked and not ui.moved and ui.mouse.buttons[MouseButton.left].clicks == 2


proc released(ui: Ui; id: Id): bool =
  ui.activeIds[MouseButton.left] == id and ui.mouse.buttons[MouseButton.left].released


proc interactGrip(ui: var Ui; id: Id; disabled: bool): Handle =
  let active = ui.activeIds[MouseButton.left]

  if active != 0 and active != id:
    return Handle(id: id)

  ui.interact(id, disabled)


proc isEngaged(ui: Ui; handle: Handle): bool =
  handle.hovered or handle.held or handle.clicked or ui.released(handle.id)


proc takeGrab(ui: var Ui; frame: DockFrame; path: seq[int]; box, splitter, grip: Id) =
  if ui.dockGrab.space != frame.id or ui.dockGrab.path != path:
    return

  ui.dockGrab = DockGrab()

  if ui.mouse.buttons[MouseButton.left].down:
    ui.previousBounds.del(box)
    ui.previousBounds.del(splitter)
    ui.activeIds[MouseButton.left] = grip


proc childSizing(node: DockNode; index: int; path: seq[int]): seq[Property] =
  let share = if index == 0: node.ratio else: 1 - node.ratio
  sizing(path & index, share, node.orientation)


proc openLeaf(ui: var Ui; frame: var DockFrame; node: DockNode; path: seq[int]; size: seq[Property]) =
  let box = ui.boxAt(hash((hash("leaf"), path)), "", node.leafClasses, size)
  var leaf = DockLeaf(path: path, box: box.id, keys: node.tabs, gap: node.gap)
  frame.boxes[path] = box.node

  if node.gap:
    leaf.tabs = TabsFrame(root: box, strip: box.node, plainBody: box)
    ui.closeBox(box)
    frame.leaves.add leaf
    return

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
  metrics: DockMetrics
)


proc openSplit(
  ui: var Ui;
  frame: var DockFrame;
  node: var DockNode;
  path: seq[int];
  size: seq[Property];
  metrics: DockMetrics
) =
  let orientation = node.orientation
  let box = ui.boxAt(hash((hash("split"), path)), "", dockSplitClass.orientedClasses(orientation, []), size)
  let splitter = hash((box.id, hash("splitter")))
  let class = dockSplitterClass.orientedClasses(orientation, [])
  let gripId = hash((box.id, hash("grip")))
  ui.takeGrab(frame, path, box.id, splitter, gripId)
  var handle = ui.interactGrip(gripId, ui.nodes[box.node].style.disabled)
  let barStyle = ui.computeChildStyle(handle, class, [])
  var grip = DockGrip(handle: handle, bar: splitter, path: path, orientation: orientation)

  if ui.isEngaged(handle):
    var resting = Handle(id: handle.id)
    grip.idle = ui.computeChildStyle(resting, class, [])

  ui.resizeSplit(node, handle, box.id, splitter, metrics)
  ui.openNode(frame, node.children[0], path & 0, node.childSizing(0, path), metrics)
  let bar = ui.openBox(splitter, "", class, [], false)
  ui.nodes[bar.node].style = barStyle
  ui.nodes[bar.node].states = handle.statesOf(barStyle)
  ui.closeBox(bar)
  grip.node = bar.node
  frame.grips.add grip
  frame.boxes[path] = box.node
  frame.splitters[path] = bar.node
  ui.openNode(frame, node.children[1], path & 1, node.childSizing(1, path), metrics)
  ui.closeBox(box)


proc openNode(
  ui: var Ui;
  frame: var DockFrame;
  node: var DockNode;
  path: seq[int];
  size: seq[Property];
  metrics: DockMetrics
) =
  if node.kind == dockTabsKind:
    ui.openLeaf(frame, node, path, size)
    return

  ui.openSplit(frame, node, path, size, metrics)


proc prune(node: var DockNode)


proc orientation(edge: DockEdge): Orientation =
  if edge in {leftDrop, rightDrop}: horizontal else: vertical


proc side(edge: DockEdge): int =
  if edge in {leftDrop, topDrop}: 0 else: 1


proc bareEdge(node: DockNode; edge: DockEdge): bool =
  if node.kind == dockTabsKind:
    return node.tabs.len == 0

  node.orientation == edge.orientation and node.children[edge.side].bareEdge(edge)


proc boxBounds(ui: Ui; frame: DockFrame; path: seq[int]): Bounds =
  ui.previousBounds.getOrDefault(ui.nodes[frame.boxes[path]].id)


proc isHidden(bounds: Bounds): bool =
  bounds.size.x <= 0 or bounds.size.y <= 0


proc openEdge(ui: var Ui; frame: var DockFrame; edge: DockEdge; area: Vec2; metrics: DockMetrics) =
  let axis = ord(edge.orientation)
  let class = dockSplitterClass.orientedClasses(edge.orientation, [dockEdgeClass])
  var size = area
  size[axis] = metrics.thickness[axis]
  var offset = vec2(0, 0)
  offset[axis] = (area[axis] - size[axis]) * edge.side.float32

  let id = hash((frame.id, hash("edge"), ord(edge)))
  let style = [width(size.x), height(size.y), clickThrough(true)]
  var handle = ui.interactGrip(hash((id, hash("grip"))), ui.nodes[frame.root.node].style.disabled)
  let computed = ui.computeStyle(handle, class, [], style, {})
  var grip = DockGrip(handle: handle, bar: id, edge: edge, orientation: edge.orientation)

  if ui.isEngaged(handle):
    var resting = Handle(id: handle.id)
    grip.idle = ui.computeStyle(resting, class, [], style, {})

  let bar = Handle(id: id)
  grip.node = ui.openFloating(bar, class, computed)
  ui.nodes[grip.node].placement = placement(frame.root.anchor(vec2(0, 0), offset), vec2(0, 0), pinned = true)
  ui.closeBox(bar)
  frame.grips.add grip


proc inside(point, position, size: Vec2): bool


proc shownTabs(ui: Ui; leaf: DockLeaf): seq[tuple[index: int; bounds: Bounds]]


proc controls(ui: Ui; frame: DockFrame): seq[ClipRect] =
  for leaf in frame.leaves:
    for tab in ui.shownTabs(leaf):
      result.add ClipRect(position: tab.bounds.position, size: tab.bounds.size)

  for bar in ui.previousScrollBars.keys:
    let bounds = ui.previousBounds.getOrDefault(bar)
    result.add ClipRect(position: bounds.position, size: bounds.size)


proc overControl(ui: Ui; controls: seq[ClipRect]): bool =
  for control in controls:
    if ui.mouse.position.inside(control.position, control.size):
      return true


proc openEdges(ui: var Ui; frame: var DockFrame; root: DockNode; area: Vec2; metrics: DockMetrics) =
  if area.x <= 0 or area.y <= 0:
    return

  for edge in leftDrop .. bottomDrop:
    if not root.bareEdge(edge):
      ui.openEdge(frame, edge, area, metrics)


proc panelStretches(ui: Ui; frame: DockFrame; grip: DockGrip): seq[DockStretch] =
  let axis = ord(grip.orientation)
  let bar = ui.previousBounds.getOrDefault(grip.bar)

  for leaf in frame.leaves:
    let panel = ui.previousBounds.getOrDefault(leaf.box)
    let before = panel.position[axis] + panel.size[axis] < bar.position[axis] - dockTouch
    let after = panel.position[axis] > bar.position[axis] + bar.size[axis] + dockTouch
    let first = max(panel.position[1 - axis], bar.position[1 - axis])
    let last = min(panel.position[1 - axis] + panel.size[1 - axis], bar.position[1 - axis] + bar.size[1 - axis])

    if not before and not after and first < last and ui.shownTabs(leaf).len > 0:
      result.add (first, last)


proc handleStretch(ui: Ui; frame: DockFrame; grip: DockGrip; metrics: DockMetrics): DockStretch =
  let axis = ord(grip.orientation)
  let across = ui.mouse.position[1 - axis]
  let crossing = metrics.thickness[1 - axis] + dockTouch
  var stretches = ui.panelStretches(frame, grip)
  stretches.sort()
  var joined: DockStretch

  for stretch in stretches:
    if joined.last > joined.first and stretch.first <= joined.last + crossing:
      joined.last = max(joined.last, stretch.last)
    else:
      joined = stretch

    if across >= joined.first and across < joined.last:
      result = joined


proc openGrip(ui: var Ui; frame: DockFrame; grip: var DockGrip; metrics: DockMetrics) =
  let axis = ord(grip.orientation)
  let bar = ui.previousBounds.getOrDefault(grip.bar)
  var stretch: DockStretch = (bar.position[1 - axis], bar.position[1 - axis] + bar.size[1 - axis])

  if not grip.handle.held:
    stretch = ui.handleStretch(frame, grip, metrics)

  if not grip.handle.held and (bar.size[axis] <= 0 or stretch.last <= stretch.first):
    return

  var size, fraction, offset: Vec2
  size[axis] = bar.size[axis] + dockGripReach * 2
  size[1 - axis] = stretch.last - stretch.first
  fraction[axis] = 0.5
  offset[1 - axis] = stretch.first - bar.position[1 - axis]

  var handle = grip.handle
  let computed = ui.computeStyle(handle, [], [], [width(size.x), height(size.y)], {})
  handle.node = ui.openFloating(handle, [], computed)
  let start = Anchor(kind: boxAnchor, target: grip.bar, fraction: fraction, offset: offset)
  ui.nodes[handle.node].placement = placement(start, fraction, pinned = true)
  ui.nodes[handle.node].style.cursor = ui.nodes[grip.node].style.cursor
  grip.handle.node = handle.node

  if grip.edge == centerDrop:
    ui.defaultCursor(handle.node, grip.orientation.splitCursor)

  ui.closeBox(handle)


proc shownChild(ui: Ui; frame: DockFrame; path: seq[int]; wanted: int): int =
  if ui.boxBounds(frame, path & wanted).isHidden: 1 - wanted else: wanted


proc isSectioned(
  ui: Ui;
  frame: DockFrame;
  node: DockNode;
  path: seq[int];
  orientation: Orientation;
  near: int
): bool =
  if node.kind == dockTabsKind:
    return false

  let index = ui.shownChild(frame, path, near)
  let bothShown = index == near and ui.shownChild(frame, path, 1 - near) == 1 - near

  if node.orientation != orientation and bothShown:
    return true

  ui.isSectioned(frame, node.children[index], path & index, orientation, near)


proc sectionUnder(ui: Ui; frame: DockFrame; node: DockNode; path: seq[int]): int =
  let second = ui.boxBounds(frame, path & 1).position.along(node.orientation)
  let pointed = if ui.mouse.position.along(node.orientation) < second: 0 else: 1
  ui.shownChild(frame, path, pointed)


proc borderAt(
  ui: Ui;
  frame: DockFrame;
  node: DockNode;
  border: DockBorder;
  orientation: Orientation;
  near: int;
  whole: bool
): DockBorder =
  let path = border.path

  if node.kind == dockTabsKind or whole and node.orientation != orientation:
    return border

  if node.orientation != orientation:
    let index = ui.sectionUnder(frame, node, path)
    let section = DockBorder(path: path & index, section: path & index)
    return ui.borderAt(frame, node.children[index], section, orientation, near, whole)

  let index = ui.shownChild(frame, path, near)
  let nested = DockBorder(path: path & index, section: border.section)
  ui.borderAt(frame, node.children[index], nested, orientation, near, whole)


proc isBlank(ui: Ui; frame: DockFrame; path: seq[int]): bool =
  for leaf in frame.leaves:
    if leaf.path == path:
      return ui.shownTabs(leaf).len == 0


proc uncovered(ui: Ui; grip: DockGrip; controls: seq[ClipRect]): tuple[first, last: float32] =
  let bounds = ui.previousBounds.getOrDefault(grip.handle.id)
  let shown = bounds.clip.intersect(ClipRect(position: bounds.position, size: bounds.size))
  let axis = ord(grip.orientation)
  let across = ui.mouse.position[1 - axis]
  result = (shown.position[axis], shown.position[axis] + shown.size[axis])

  for control in controls:
    let first = control.position[axis]
    let last = first + control.size[axis]
    let beside = across >= control.position[1 - axis] and across < control.position[1 - axis] + control.size[1 - axis]

    if beside and first > result.first and first < result.last:
      result.last = first
    elif beside and last > result.first and last < result.last:
      result.first = last


proc pointed(ui: Ui; grip: DockGrip; sectioned: array[2, bool]; controls: seq[ClipRect]): DockPoint =
  let (first, last) = ui.uncovered(grip, controls)
  let offset = ui.mouse.position.along(grip.orientation) - (first + last) / 2
  let middle = sectioned[0] and sectioned[1] and abs(offset) < (last - first) / 6
  let side = if offset < 0: 0 else: 1
  DockPoint(side: side, whole: middle or not sectioned[side])


proc atCorner(ui: Ui; frame: DockFrame; section: seq[int]; orientation: Orientation): bool =
  let across = 1 - ord(orientation)
  let bounds = ui.boxBounds(frame, section)
  let reach = min(dockCornerReach, bounds.size[across] / 3)
  let offset = ui.mouse.position[across] - bounds.position[across]
  offset < reach or offset >= bounds.size[across] - reach


proc outermost(point: DockPoint; sectioned: array[2, bool]): DockPoint =
  let side = if sectioned[1 - point.side]: point.side else: 1 - point.side
  DockPoint(side: side, whole: true)


proc boxLength(ui: Ui; frame: DockFrame; path: seq[int]; orientation: Orientation): float32 =
  ui.boxBounds(frame, path).size.along(orientation)


proc gapRoom(node: DockNode; near: int; orientation: Orientation; length: float32; metrics: DockMetrics): float32 =
  length - metrics.thickness.along(orientation) - node.nearMinimum(near, orientation, length, metrics)


proc fitsGap(
  ui: Ui;
  frame: DockFrame;
  root: var DockNode;
  path: seq[int];
  near: int;
  orientation: Orientation;
  metrics: DockMetrics
): bool =
  let length = ui.boxLength(frame, path, orientation)
  root.nodeAt(path).gapRoom(near, orientation, length, metrics) >= metrics.gap.along(orientation)


proc isGapAlong(root: var DockNode; path: seq[int]; orientation: Orientation): bool =
  root.nodeAt(path).gap and root.nodeAt(path[0 .. ^2]).orientation == orientation


proc splitterChange(
  ui: Ui;
  frame: DockFrame;
  root: var DockNode;
  grip: DockGrip;
  controls: seq[ClipRect];
  metrics: DockMetrics
): DockGapChange =
  let path = grip.path
  let node = root.nodeAt(path)
  let orientation = grip.orientation
  var sectioned: array[2, bool]
  var borders: array[2, DockBorder]

  for side in 0 .. 1:
    sectioned[side] = ui.isSectioned(frame, node.children[side], path & side, orientation, 1 - side)

  var point = ui.pointed(grip, sectioned, controls)

  if not point.whole:
    let start = DockBorder(path: path & point.side, section: path & point.side)
    let border = ui.borderAt(frame, node.children[point.side], start, orientation, 1 - point.side, false)

    if ui.atCorner(frame, border.section, orientation):
      point = point.outermost(sectioned)

  for side in 0 .. 1:
    let start = DockBorder(path: path & side, section: path & side)
    let whole = point.whole or side != point.side
    borders[side] = ui.borderAt(frame, node.children[side], start, orientation, 1 - side, whole)

  let sharesGap = not point.whole and node.children[1 - point.side].bordersGap(point.side, orientation)

  if sharesGap and not root.isGapAlong(borders[point.side].path, orientation):
    return DockGapChange(
      found: true,
      removes: true,
      separates: true,
      path: path,
      section: borders[point.side].section,
      lit: point.side,
      orientation: orientation,
      side: point.side
    )

  for side in [point.side, 1 - point.side]:
    let border = borders[side]

    if root.isGapAlong(border.path, orientation):
      return DockGapChange(found: true, removes: true, path: border.path, section: border.section, lit: side)

  if ui.isBlank(frame, borders[0].path) or ui.isBlank(frame, borders[1].path):
    return

  let fits = ui.fitsGap(frame, root, borders[point.side].section, 1 - point.side, orientation, metrics)
  let side = if fits or not point.whole: point.side else: 1 - point.side
  let section = borders[side].section

  if not ui.fitsGap(frame, root, section, 1 - side, orientation, metrics):
    return

  DockGapChange(
    found: true,
    detaches: not point.whole,
    path: section,
    section: section,
    lit: side,
    orientation: orientation,
    side: 1 - side
  )


proc edgeChange(
  ui: Ui;
  frame: DockFrame;
  root: var DockNode;
  grip: DockGrip;
  controls: seq[ClipRect];
  metrics: DockMetrics
): DockGapChange =
  let near = grip.edge.side
  let orientation = grip.orientation
  var sectioned: array[2, bool]
  sectioned[1 - near] = ui.isSectioned(frame, root, @[], orientation, near)
  var point = ui.pointed(grip, sectioned, controls)
  var border = ui.borderAt(frame, root, DockBorder(), orientation, near, point.whole)

  if not point.whole and ui.atCorner(frame, border.section, orientation):
    point = point.outermost(sectioned)
    border = ui.borderAt(frame, root, DockBorder(), orientation, near, true)

  if ui.isBlank(frame, border.path) or not ui.fitsGap(frame, root, border.section, near, orientation, metrics):
    return

  let lit = if point.whole: near else: 1 - near
  DockGapChange(
    found: true, path: border.section, section: border.section, lit: lit, orientation: orientation, side: near
  )


proc openLight(ui: var Ui; frame: DockFrame; id: Id; class: openArray[Class]; style: ComputedStyle; bounds: Bounds) =
  let root = ui.previousBounds.getOrDefault(frame.id).position
  let light = Handle(id: id)
  let node = ui.openFloating(light, class, style)
  ui.nodes[node].style.width = bounds.size.x.pixels
  ui.nodes[node].style.height = bounds.size.y.pixels
  ui.nodes[node].style.clickThrough = true
  let start = frame.root.anchor(vec2(0, 0), bounds.position - root)
  ui.nodes[node].placement = placement(start, vec2(0, 0), pinned = true)
  ui.closeBox(light)


proc glowGradient(shade: Color; orientation: Orientation; lit: int): Gradient =
  result.direction = if orientation == horizontal: Direction.row else: Direction.column

  for strength in dockGlowFalloff:
    result.colors.add color(shade.r, shade.g, shade.b, shade.a * strength)

  if lit == 0:
    result.colors.reverse()


proc openGlow(ui: var Ui; frame: DockFrame; grip: DockGrip; change: DockGapChange; line: Bounds) =
  let axis = ord(grip.orientation)
  let class = dockGlowClass.orientedClasses(grip.orientation, [])
  var handle = grip.handle
  var style = ui.computeStyle(handle, class, [], [], {})
  let filled = if change.separates: change.section else: change.path
  let room = ui.boxLength(frame, filled, grip.orientation)
  let depth = min(vec2(style.width.pixelsOr(0), style.height.pixelsOr(0))[axis], room)
  var bounds = line
  bounds.size[axis] = depth
  bounds.position[axis] = if change.lit == 0: line.position[axis] - depth else: line.position[axis] + line.size[axis]
  style.gradient = glowGradient(style.background, grip.orientation, change.lit)
  style.background = color(0, 0, 0, 0)
  ui.openLight(frame, hash((grip.bar, hash("glow"))), class, style, bounds)


proc lightSide(ui: var Ui; frame: DockFrame; grip: DockGrip; change: DockGapChange) =
  let axis = ord(grip.orientation)
  let bar = ui.previousBounds.getOrDefault(grip.bar)
  var section = ui.boxBounds(frame, change.section)
  section.size[axis] = bar.size[axis]
  section.position[axis] = bar.position[axis]
  let whole = ClipRect(position: bar.position, size: bar.size)
  let lit = ClipRect(position: section.position, size: section.size).intersect(whole)
  section.position = lit.position
  section.size = lit.size
  ui.openGlow(frame, grip, change, section)
  let grabsSection = grip.edge != centerDrop or change.separates or change.detaches
  let line = if grabsSection: section else: bar
  let node = ui.nodes[grip.node]
  ui.openLight(frame, hash((grip.bar, hash("side"))), node.classes, node.style, line)


proc lightBar(ui: var Ui; frame: DockFrame; grip: DockGrip; change: DockGapChange) =
  let splits = grip.edge == centerDrop
  let waits = ui.dockPressed.separates or ui.pulls(grip.handle.id) and not ui.pushes
  let dragged = grip.handle.held and ui.moved and not waits

  if splits and (dragged or not change.found):
    return

  if change.found:
    ui.lightSide(frame, grip, change)

  ui.nodes[grip.node].style = grip.idle


proc columnOf(root: var DockNode; bar: seq[int]): seq[int] =
  let orientation = root.nodeAt(bar).orientation
  result = bar

  while result.len > 0 and root.nodeAt(result[0 .. ^2]).orientation == orientation:
    result.setLen(result.len - 1)


proc columnsTop(root: var DockNode; column: seq[int]; orientation: Orientation): seq[int] =
  result = column

  while result.len > 0 and root.nodeAt(result[0 .. ^2]).orientation != orientation:
    result.setLen(result.len - 1)


proc addColumns(node: DockNode; path: seq[int]; orientation: Orientation; columns: var seq[seq[int]]) =
  if node.kind == dockTabsKind or node.orientation == orientation:
    columns.add path
    return

  for index, child in node.children:
    child.addColumns(path & index, orientation, columns)


proc across(orientation: Orientation): Orientation =
  if orientation == horizontal: vertical else: horizontal


proc addParts(
  node: DockNode;
  path: seq[int];
  orientation: Orientation;
  length: float32;
  metrics: DockMetrics;
  parts: var seq[DockPart]
) =
  if node.kind == dockTabsKind or node.orientation != orientation:
    parts.add DockPart(node: node, path: path, length: length)
    return

  for index, child in node.children:
    child.addParts(path & index, orientation, node.childLength(index, length, metrics), metrics, parts)


proc joinedParts(parts: seq[DockPart]; orientation: Orientation; metrics: DockMetrics): DockPart =
  result = parts[^1]

  for index in countdown(parts.high - 1, 0):
    result = parts[index].beside(result, orientation, metrics)


proc isInside(path, outer: seq[int]): bool =
  path.len >= outer.len and path[0 ..< outer.len] == outer


proc cutAtBar(ui: Ui; frame: DockFrame; root: var DockNode; bar: seq[int]; metrics: DockMetrics): DockCut =
  let orientation = root.nodeAt(bar).orientation
  let column = root.columnOf(bar)
  var parts: seq[DockPart]
  root.nodeAt(column).addParts(column, orientation, ui.boxLength(frame, column, orientation), metrics, parts)

  for part in parts:
    if ui.boxBounds(frame, part.path).isHidden:
      return

  var middle = 0

  while not parts[middle].path.isInside(bar & 1):
    inc middle

  let gaps = [parts[middle - 1].node.gap, parts[middle].node.gap]

  if gaps[0] == gaps[1]:
    return

  result = DockCut(found: true, side: if gaps[1]: 1 else: 0)

  if result.side == 1:
    result.content = parts[0 ..< middle].joinedParts(orientation, metrics)
    result.gap = parts[middle].length
    result.beyond = parts[middle + 1 .. ^1]
  else:
    result.content = parts[middle .. ^1].joinedParts(orientation, metrics)
    result.gap = parts[middle - 1].length
    result.beyond = parts[0 ..< middle - 1]


proc sharedGap(cuts: seq[DockCut]; orientation: Orientation; metrics: DockMetrics): float32 =
  let smallest = metrics.gap.along(orientation)
  let leftover = metrics.thickness.along(orientation) + smallest
  result = Inf

  for cut in cuts:
    result = min(result, cut.gap)

  let shortest = result

  for cut in cuts:
    let extra = cut.gap - shortest

    if extra > dockTouch and extra < leftover:
      result = shortest - leftover

  if result < smallest:
    result = 0


proc snapsBeside(ui: Ui; frame: DockFrame; root: var DockNode; grip: DockGrip; metrics: DockMetrics): seq[DockSnap] =
  let own = ui.cutAtBar(frame, root, grip.path, metrics)

  if not own.found:
    return

  let column = root.columnOf(grip.path)
  let top = root.columnsTop(column, grip.orientation)
  var columns: seq[seq[int]]
  root.nodeAt(top).addColumns(top, grip.orientation, columns)
  let index = columns.find(column)

  for other in frame.grips:
    let bounds = ui.previousBounds.getOrDefault(other.bar)

    if other.edge != centerDrop or other.orientation != grip.orientation or bounds.isHidden:
      discard
    elif abs(columns.find(root.columnOf(other.path)) - index) == 1 and root.columnOf(other.path) in columns:
      let cut = ui.cutAtBar(frame, root, other.path, metrics)
      let center = (bounds.position + bounds.size / 2).along(grip.orientation)

      if cut.found and cut.side == own.side and @[own, cut].sharedGap(grip.orientation, metrics) > 0:
        let beside = root.columnOf(other.path)
        let before = columns.find(beside) < index
        result.add DockSnap(kind: joinSnap, column: beside, bar: other.path, center: center, before: before)


proc snapsAlong(ui: Ui; frame: DockFrame; grip: DockGrip): seq[DockSnap] =
  for other in frame.grips:
    let parallel = other.edge == centerDrop and other.orientation == grip.orientation
    let bounds = ui.previousBounds.getOrDefault(other.bar)

    if parallel and not bounds.isHidden and not other.path.isInside(grip.path) and
      ui.panelStretches(frame, other).len > 0:
      let center = (bounds.position + bounds.size / 2).along(grip.orientation)
      result.add DockSnap(kind: alignSnap, bar: other.path, center: center)


proc alignedSnaps(ui: Ui; grip: DockGrip): seq[DockSnap] =
  for snap in ui.dockSnaps:
    if snap.kind != heldSnap and abs(snap.center - ui.center(grip.bar, grip.orientation)) <= dockTouch:
      result.add snap


proc joinColumns(frame: var DockFrame; root: var DockNode; grip: DockGrip; snaps: seq[DockSnap]) =
  let column = root.columnOf(grip.path)
  var join = DockJoin(columns: @[column], bars: @[grip.path], orientation: grip.orientation)

  for snap in snaps:
    let place = if snap.before: 0 else: join.columns.len

    if snap.kind == joinSnap and snap.column notin join.columns:
      join.columns.insert(snap.column, place)
      join.bars.insert(snap.bar, place)

  join.top = root.columnsTop(column, grip.orientation)
  frame.joins.add join


proc joins(snaps: seq[DockSnap]): bool =
  for snap in snaps:
    if snap.kind == joinSnap:
      return true


proc markAligned(ui: var Ui; node: int; orientation: Orientation) =
  let class = dockSplitterClass.orientedClasses(orientation, [dockAlignedClass])
  let bar = ui.nodes[node].style
  var resting = Handle()
  var style = ui.computeStyle(resting, class, [], [], {})
  style.width = bar.width
  style.height = bar.height
  ui.nodes[node].style = style


proc markSnaps(ui: var Ui; frame: DockFrame; grip: DockGrip; snaps: seq[DockSnap]) =
  let held = ui.nodes[grip.node].style

  for snap in snaps:
    if snap.kind == alignSnap:
      ui.markAligned(frame.splitters[snap.bar], grip.orientation)

  for snap in snaps:
    if snap.kind == joinSnap:
      ui.nodes[frame.splitters[snap.bar]].style = held

  if not snaps.joins:
    ui.markAligned(grip.node, grip.orientation)


proc snapGrip(ui: var Ui; frame: var DockFrame; root: var DockNode; grip: DockGrip; metrics: DockMetrics) =
  if grip.handle.mouseDown:
    ui.dockDragged = false

  ui.dockDragged = ui.dockDragged or grip.handle.held and ui.moved

  if ui.dockPressed.separates or ui.previousBounds.getOrDefault(grip.bar).isHidden:
    return

  ui.dockSnaps = ui.snapsAlong(frame, grip) & ui.snapsBeside(frame, root, grip, metrics)
  let aligned = ui.alignedSnaps(grip)

  if not ui.dockDragged or aligned.len == 0 or ui.pulls(grip.handle.id) and not ui.pushes:
    return

  if not ui.released(grip.handle.id):
    ui.markSnaps(frame, grip, aligned)
  elif aligned.joins:
    frame.joinColumns(root, grip, aligned)


proc holds(node: DockNode; path: seq[int]): bool =
  path.len == 0 or node.kind == dockSplitKind and node.children[path[0]].holds(path[1 .. ^1])


proc isSeparable(root: var DockNode; change: DockGapChange): bool =
  if not change.separates or not root.holds(change.section):
    return false

  let node = root.nodeAt(change.path)
  node.orientation == change.orientation and node.children[1 - change.side].bordersGap(change.side, change.orientation)


proc isDetachable(root: var DockNode; pull: DockPull): bool =
  let section = pull.change.section

  if not root.holds(section) or root.nodeAt(pull.path).orientation != pull.change.orientation:
    return false

  if not pull.detached:
    return not root.nodeAt(section).bordersGap(pull.change.side, pull.change.orientation)

  let node = root.nodeAt(section)
  node.kind == dockSplitKind and node.orientation == pull.change.orientation and node.children[pull.change.side].gap


proc pullPanel(ui: var Ui; frame: var DockFrame; root: var DockNode; grip: DockGrip; metrics: DockMetrics) =
  let pull = ui.dockPull
  let holdsPanel = pull.detached and pull.space == frame.id and grip.path == pull.change.section

  if not grip.handle.held or not holdsPanel and not ui.pulls(grip.handle.id):
    return

  if not root.isDetachable(pull):
    ui.dockPull = DockPull()
    ui.dockPressed.detaches = false
    return

  let smallest = (metrics.thickness + metrics.gap).along(pull.change.orientation)

  if pull.detached:
    frame.pulled = ui.pullReach < smallest / 2
  else:
    frame.pulled = ui.moved and ui.pullReach >= smallest


proc engageGrip(
  ui: var Ui;
  frame: var DockFrame;
  root: var DockNode;
  grip: DockGrip;
  controls: seq[ClipRect];
  metrics: DockMetrics
) =
  let splits = grip.edge == centerDrop
  var change: DockGapChange

  if splits:
    change = ui.splitterChange(frame, root, grip, controls, metrics)
  else:
    change = ui.edgeChange(frame, root, grip, controls, metrics)

  if grip.handle.mouseDown:
    ui.dockPressed = change
    ui.dockPressed.removes = false

  if grip.handle.mouseDown and change.detaches:
    let center = ui.center(grip.bar, grip.orientation)
    ui.dockPull = DockPull(space: frame.id, grip: grip.handle.id, path: grip.path, change: change, center: center)

  ui.pullPanel(frame, root, grip, metrics)

  if not root.isSeparable(ui.dockPressed):
    ui.dockPressed.separates = false

  if grip.handle.held and (ui.dockPressed.separates or ui.pulls(grip.handle.id)):
    change = ui.dockPressed

  ui.lightBar(frame, grip, change)

  if splits and (grip.handle.held or ui.released(grip.handle.id)):
    ui.snapGrip(frame, root, grip, metrics)

  if grip.handle.held and ui.moved and ui.dockPressed.separates:
    frame.gapChanges.add ui.dockPressed
    ui.dockPressed = DockGapChange()

  if not splits and change.found and grip.handle.hovered and grip.handle.node > 0:
    ui.defaultCursor(grip.handle.node, pointerCursor)

  if change.found and ui.doubleClicked(grip.handle):
    frame.gapChanges.add change


proc outerLast(first, second: DockGrip): int =
  let edges = cmp(first.edge != centerDrop, second.edge != centerDrop)
  if edges != 0: edges else: cmp(second.path.len, first.path.len)


proc openGrips(ui: var Ui; frame: var DockFrame; root: var DockNode; metrics: DockMetrics) =
  let controls = ui.controls(frame)
  let covered = ui.overControl(controls)
  frame.grips.sort(outerLast)

  for grip in frame.grips.mitems:
    if grip.handle.held or not covered:
      ui.openGrip(frame, grip, metrics)

  for grip in frame.grips:
    if ui.isEngaged(grip.handle):
      ui.engageGrip(frame, root, grip, controls, metrics)


proc openDockSpace*(ui: var Ui; site: Id; layout: var DockLayout; class: openArray[Class]; style: openArray[Property]) =
  let left = ui.mouse.buttons[MouseButton.left]

  if not ui.mouse.shift or not (left.down or left.released):
    ui.floatLatch = false

  var frame = DockFrame()
  frame.root = ui.boxAt(site, "", withClass(dockSpaceClass, class), style)
  frame.id = frame.root.id
  ui.dockPresent[frame.id] = initHashSet[string]()
  layout.root.sanitize()
  layout.root.prune()

  let area = ui.previousBounds.getOrDefault(frame.id).size
  let metrics = ui.dockMetrics
  ui.openNode(frame, layout.root, @[], sizing(@[], 1, horizontal), metrics)
  ui.openEdges(frame, layout.root, area, metrics)
  ui.openGrips(frame, layout.root, metrics)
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

    if leaf.gap:
      ui.leafDrop(leaf, false, tabs, result)
      return

  ui.rootDrop(frame, result)

  if result.found or index < 0:
    return

  ui.leafDrop(frame.leaves[index], index == source, tabs, result)


proc shifted(ui: Ui): bool =
  ui.mouse.shift and not ui.floatLatch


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


proc insert(node: var DockNode; key: string; edge: DockEdge; index: int; share: float32) =
  let fresh = DockNode(kind: dockTabsKind, tabs: @[key], active: key)

  if node.kind == dockTabsKind and node.tabs.len == 0:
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


proc dock(layout: var DockLayout; drop: DockDrop) =
  if drop.root:
    layout.root.insert(drop.key, drop.edge, 0, dockRootShare)
    return

  layout.root.nodeAt(drop.path).insert(drop.key, drop.edge, drop.index, 0.5)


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
  node.kind == dockTabsKind and node.tabs.len == 0 and not node.gap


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


proc markVacant(frame: DockFrame; node: var DockNode; path: seq[int]) =
  if node.kind == dockTabsKind:
    node.vacant = not node.gap and not frame.showsTab(path)
    return

  for index in 0 .. 1:
    frame.markVacant(node.children[index], path & index)

  node.vacant = node.children[0].vacant and node.children[1].vacant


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
    if child.vacant:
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


proc withGap(
  content: DockNode;
  side: int;
  orientation: Orientation;
  length, total: float32;
  metrics: DockMetrics
): DockNode =
  let thickness = metrics.thickness.along(orientation)

  if side == 0:
    result = dockSplit(orientation, 0, content, dockGap())
    result.setFirst(length, total, metrics)
    return

  result = dockSplit(orientation, 1, dockGap(), content)
  result.setFirst(total - thickness - length, total, metrics)


proc insertGap(
  node: var DockNode;
  orientation: Orientation;
  index: int;
  length, wanted: float32;
  metrics: DockMetrics
) =
  let thickness = metrics.thickness.along(orientation)
  let room = node.gapRoom(index, orientation, length, metrics)

  if room < metrics.gap.along(orientation):
    return

  let extent = clamp(wanted, metrics.gap.along(orientation), room)
  let rest = length - thickness - extent
  var content = node
  content.resizeNear(index, orientation, length, rest, metrics)
  node = content.withGap(1 - index, orientation, rest, length, metrics)


proc areaAt(node: DockNode; path: seq[int]; area: Vec2; metrics: DockMetrics): Vec2 =
  if path.len == 0:
    return area

  let index = path[0]
  let inner = if node.onlyShown == index: area else: node.childArea(index, area, metrics)
  node.children[index].areaAt(path[1 .. ^1], inner, metrics)


proc removeGap(layout: var DockLayout; path: seq[int]; area: Vec2; metrics: DockMetrics) =
  let index = path[^1]
  let parent = addr layout.root.nodeAt(path[0 .. ^2])
  let length = layout.root.areaAt(path[0 .. ^2], area, metrics).along(parent.orientation)
  let before = parent[].childLength(1 - index, length, metrics)
  var kept = parent.children[1 - index]
  kept.resizeNear(index, parent.orientation, before, length, metrics)
  parent[] = kept


proc pluckGap(node: var DockNode; near: int; length, taken: float32; metrics: DockMetrics) =
  if node.children[near].gap:
    let kept = node.children[1 - near]
    node = kept
    return

  let nearLength = node.childLength(near, length, metrics)
  let farLength = node.childLength(1 - near, length, metrics)
  node.children[near].pluckGap(near, nearLength, taken, metrics)
  node.setFirst(if near == 0: nearLength - taken else: farLength, length - taken, metrics)


proc divideGap(
  ui: Ui;
  frame: DockFrame;
  node: var DockNode;
  path, section: seq[int];
  side: int;
  total: float32;
  metrics: DockMetrics
): seq[int] =
  if section.len == 0:
    return

  let orientation = node.orientation
  let index = section[0]
  let length = ui.boxLength(frame, path & index, orientation)
  let other = ui.boxBounds(frame, path & (1 - index))
  var content = node.children[side]
  var share = total

  if content.orientation == orientation and not other.isHidden:
    share = total - metrics.thickness.along(orientation) - other.size.along(orientation)
    content.setFirst(if index == 0: share else: other.size.along(orientation), total, metrics)
  elif not other.isHidden and not ui.isBlank(frame, path & (1 - index)):
    let neighbor = content.children[1 - index]
    content.children[1 - index] = neighbor.withGap(side, orientation, other.size.along(orientation), total, metrics)

  let nested = content.children[index]
  content.children[index] = nested.withGap(side, orientation, length, share, metrics)
  node = content
  index & ui.divideGap(frame, node.children[index], path & index, section[1 .. ^1], side, share, metrics)


proc nearGap(node: DockNode; near: int; length: float32; metrics: DockMetrics): float32 =
  if node.gap:
    return length

  node.children[near].nearGap(near, node.childLength(near, length, metrics), metrics)


proc separateRows(
  ui: Ui;
  frame: DockFrame;
  node: DockNode;
  content: seq[int];
  side: int;
  lengths: array[2, float32];
  metrics: DockMetrics
): DockRows =
  let rows = node.children[side]
  let orientation = node.orientation
  let across = orientation.across
  let first = ui.boxBounds(frame, content & 0)
  let second = ui.boxBounds(frame, content & 1)

  if rows.orientation == orientation or first.isHidden or second.isHidden:
    return

  let height = ui.boxLength(frame, content, across)
  let at = first.size.along(across)
  result = node.children[1 - side].cutAcross(across, at, height, lengths[1 - side], metrics)

  if not result.found:
    return

  let contents = [
    DockPart(node: rows.children[0], length: lengths[side]),
    DockPart(node: rows.children[1], length: lengths[side])
  ]
  let above = DockPart(node: result.first, length: lengths[1 - side])
  let below = DockPart(node: result.second, length: lengths[1 - side])

  if side == 0:
    result.first = contents[0].beside(above, orientation, metrics).node
    result.second = contents[1].beside(below, orientation, metrics).node
  else:
    result.first = above.beside(contents[0], orientation, metrics).node
    result.second = below.beside(contents[1], orientation, metrics).node


proc separate(
  ui: Ui;
  frame: DockFrame;
  node: var DockNode;
  content, section: seq[int];
  side: int;
  lengths: array[2, float32];
  metrics: DockMetrics
): seq[int] =
  if section.len == 0:
    return

  let orientation = node.orientation
  let far = 1 - side
  let thickness = metrics.thickness.along(orientation)
  let total = lengths[0] + thickness + lengths[1]

  if node.children[far].gap:
    return ui.divideGap(frame, node, content, section, side, total, metrics)

  let rows = ui.separateRows(frame, node, content, side, lengths, metrics)

  if rows.found:
    let across = orientation.across
    let index = section[0]
    node = dockSplit(across, 0.5, rows.first, rows.second)
    node.setFirst(ui.boxLength(frame, content & 0, across), ui.boxLength(frame, content, across), metrics)
    let rest = section[1 .. ^1]
    return index & ui.separate(frame, node.children[index], content & index, rest, side, lengths, metrics)

  let taken = node.children[far].nearGap(side, lengths[far], metrics) + thickness
  let share = lengths[side] + taken
  node.children[far].pluckGap(side, lengths[far], taken, metrics)

  let held = node.children[side]
  node.children[side] = held.withGap(side, orientation, lengths[side], share, metrics)
  node.setFirst(if side == 0: share else: total - thickness - share, total, metrics)
  side & ui.divideGap(frame, node.children[side], content, section, side, share, metrics)


proc separateSection(
  ui: Ui;
  frame: DockFrame;
  root: var DockNode;
  change: DockGapChange;
  metrics: DockMetrics
): seq[int] =
  let path = change.path
  let content = path & change.side
  let section = change.section[content.len .. ^1]
  let node = addr root.nodeAt(path)
  let first = ui.boxLength(frame, path & 0, change.orientation)
  let second = ui.boxLength(frame, path & 1, change.orientation)
  path & ui.separate(frame, node[], content, section, change.side, [first, second], metrics)


proc beyondGap(cut: DockCut; shared: float32; orientation: Orientation; metrics: DockMetrics): DockPart =
  let thickness = metrics.thickness.along(orientation)
  let extra = cut.gap - shared

  if cut.beyond.len == 0:
    return gapPart(extra - thickness)

  result = cut.beyond.joinedParts(orientation, metrics)

  if extra <= dockTouch:
    return

  if cut.side == 1:
    return gapPart(extra - thickness).beside(result, orientation, metrics)

  result = result.beside(gapPart(extra - thickness), orientation, metrics)


proc stacked(parts: seq[DockPart]; heights: seq[float32]; orientation: Orientation; metrics: DockMetrics): DockNode =
  var stack = DockPart(node: parts[0].node, length: heights[0])

  for index in 1 .. parts.high:
    stack = stack.beside(DockPart(node: parts[index].node, length: heights[index]), orientation, metrics)

  stack.node


proc joinedColumn(ui: Ui; frame: DockFrame; root: var DockNode; join: DockJoin; metrics: DockMetrics): DockColumn =
  let orientation = join.orientation
  let across = orientation.across
  var cuts: seq[DockCut]
  var heights: seq[float32]
  var contents: seq[DockPart]
  var ending = true

  for index, bar in join.bars:
    let cut = ui.cutAtBar(frame, root, bar, metrics)

    if not cut.found:
      return

    cuts.add cut
    contents.add cut.content
    heights.add ui.boxLength(frame, join.columns[index], across)
    ending = ending and cut.beyond.len == 0

  let shared = cuts.sharedGap(orientation, metrics)

  if shared <= 0:
    return

  let side = cuts[0].side
  let total = ui.boxLength(frame, join.columns[0], orientation)
  let thickness = metrics.thickness.along(orientation)
  let content = DockPart(node: contents.stacked(heights, across, metrics), length: cuts[0].content.length)
  var gap = gapPart(total - thickness - content.length)

  if not ending:
    var beyond: seq[DockPart]

    for cut in cuts:
      beyond.add cut.beyondGap(shared, orientation, metrics)

    let rest = DockPart(node: beyond.stacked(heights, across, metrics), length: gap.length - thickness - shared)
    let parts = if side == 1: [gapPart(shared), rest] else: [rest, gapPart(shared)]
    gap = parts[0].beside(parts[1], orientation, metrics)

  let halves = if side == 1: [content, gap] else: [gap, content]
  DockColumn(node: halves[0].beside(halves[1], orientation, metrics).node, kept: true)


proc sharedLength(node: DockNode; path: seq[int]; length: float32; metrics: DockMetrics): float32 =
  if path.len == 0:
    return length

  node.children[path[0]].sharedLength(path[1 .. ^1], node.childLength(path[0], length, metrics), metrics)


proc mergeColumns(
  node: DockNode;
  path: seq[int];
  length: float32;
  join: DockJoin;
  joined: DockColumn;
  metrics: DockMetrics
): DockColumn =
  if path == join.columns[0]:
    return joined

  if path in join.columns:
    return DockColumn()

  if node.kind == dockTabsKind or node.orientation == join.orientation:
    return DockColumn(node: node, length: length, kept: true)

  var columns: array[2, DockColumn]

  for index in 0 .. 1:
    let share = node.childLength(index, length, metrics)
    columns[index] = node.children[index].mergeColumns(path & index, share, join, joined, metrics)

  for index in 0 .. 1:
    if not columns[index].kept:
      return columns[1 - index]

  let total = columns[0].length + metrics.thickness.along(node.orientation) + columns[1].length
  result = DockColumn(node: node, length: total, kept: true)
  result.node.children = @[columns[0].node, columns[1].node]
  result.node.setFirst(columns[0].length, total, metrics)


proc applyJoin(ui: var Ui; layout: var DockLayout; frame: DockFrame; join: DockJoin) =
  let metrics = ui.dockMetrics
  let top = addr layout.root.nodeAt(join.top)
  let across = top.orientation
  let total = ui.boxLength(frame, join.top, across)
  var joined = ui.joinedColumn(frame, layout.root, join, metrics)

  if not joined.kept:
    return

  joined.length = metrics.thickness.along(across) * float32(join.columns.len - 1)

  for column in join.columns:
    joined.length += top[].sharedLength(column[join.top.len .. ^1], total, metrics)

  let merged = top[].mergeColumns(join.top, total, join, joined, metrics)
  top[] = merged.node


proc barBounds(ui: Ui; frame: DockFrame; path: seq[int]): Bounds =
  ui.previousBounds.getOrDefault(ui.nodes[frame.splitters[path]].id)


proc separateGap(ui: var Ui; layout: var DockLayout; frame: DockFrame; change: DockGapChange) =
  let metrics = ui.dockMetrics
  let path = ui.separateSection(frame, layout.root, change, metrics)

  if change.removes:
    layout.removeGap(path & (1 - change.side), ui.boxBounds(frame, @[]).size, metrics)
    return

  ui.cursorId = ui.activeIds[MouseButton.left]
  ui.activeIds[MouseButton.left] = 0
  let shared = ui.barBounds(frame, change.path)
  ui.dockSnaps = @[DockSnap(center: (shared.position + shared.size / 2).along(change.orientation))]
  ui.dockGrab = DockGrab(space: frame.id, path: path)


proc changeGap(ui: var Ui; layout: var DockLayout; frame: DockFrame; change: DockGapChange) =
  if change.separates:
    ui.separateGap(layout, frame, change)
    return

  let metrics = ui.dockMetrics

  if change.removes:
    layout.removeGap(change.path, ui.boxBounds(frame, @[]).size, metrics)
    return

  let length = ui.boxLength(frame, change.path, change.orientation)
  layout.root.nodeAt(change.path).insertGap(change.orientation, change.side, length, dockGapExtent, metrics)


proc detachPanel(ui: var Ui; layout: var DockLayout; frame: DockFrame) =
  let change = ui.dockPull.change
  let metrics = ui.dockMetrics
  let length = layout.root.areaAt(change.section, ui.boxBounds(frame, @[]).size, metrics).along(change.orientation)
  let wanted = ui.pullReach - metrics.thickness.along(change.orientation)
  layout.root.nodeAt(change.section).insertGap(change.orientation, change.side, length, wanted, metrics)
  ui.dockPull.detached = true

  if not layout.root.isDetachable(ui.dockPull):
    ui.dockPull.detached = false
    return

  ui.dockPressed = DockGapChange()
  ui.dockSnaps.setLen(0)
  ui.activeIds[MouseButton.left] = 0
  ui.dockGrab = DockGrab(space: frame.id, path: change.section)


proc attachPanel(ui: var Ui; layout: var DockLayout; frame: DockFrame) =
  let change = ui.dockPull.change
  layout.removeGap(change.section & change.side, ui.boxBounds(frame, @[]).size, ui.dockMetrics)
  ui.dockPull.detached = false
  ui.dockPressed = change
  ui.dockSnaps.setLen(0)
  ui.activeIds[MouseButton.left] = ui.dockPull.grip


proc movePulled(ui: var Ui; layout: var DockLayout; frame: DockFrame) =
  if not layout.root.isDetachable(ui.dockPull):
    return

  ui.cursorId = ui.activeIds[MouseButton.left]

  if ui.dockPull.detached:
    ui.attachPanel(layout, frame)
  else:
    ui.detachPanel(layout, frame)


proc closeDockSpace*(ui: var Ui; layout: var DockLayout): Handle {.discardable.} =
  var frame = ui.dockFrames.pop()
  frame.markVacant(layout.root, @[])
  ui.collapse(frame, layout.root, @[])
  ui.unpaintEmpty(frame)

  for leaf in frame.leaves.mitems:
    ui.settle(leaf, layout)

  ui.showTargets(frame)

  for change in frame.gapChanges:
    ui.changeGap(layout, frame, change)

  if frame.pulled:
    ui.movePulled(layout, frame)

  for join in frame.joins:
    ui.applyJoin(layout, frame, join)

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

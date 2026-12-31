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
privateAccess(DockBorder)
privateAccess(DockPoint)
privateAccess(DockGapChange)
privateAccess(DockGrip)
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
  dockGapExtent = 64'f32
  dockGripReach = 5'f32

type
  DockMetrics = object
    leaf: Vec2
    gap: Vec2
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


proc dockGap*(): DockNode =
  DockNode(kind: dockTabsKind, gap: true)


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
    node.gap = false
    return

  let side = if node.children[0].gap: 1 else: 0
  node.children[side].markCentral()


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
  let gap = ui.styleOf([dockGapClass])
  DockMetrics(
    leaf: vec2(leaf.minWidth.pixelsOr(0), leaf.minHeight.pixelsOr(0)),
    gap: vec2(gap.minWidth.pixelsOr(0), gap.minHeight.pixelsOr(0)),
    thickness: vec2(across.width.pixelsOr(0), down.height.pixelsOr(0))
  )


proc minimum(node: DockNode; orientation: Orientation; metrics: DockMetrics): float32 =
  if node.gap:
    return metrics.gap.along(orientation)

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


proc bordersGap(node: DockNode; near: int; orientation: Orientation): bool =
  if node.kind == dockTabsKind:
    return node.gap

  node.orientation == orientation and node.children[near].bordersGap(near, orientation)


proc childLength(node: DockNode; index: int; length: float32; metrics: DockMetrics): float32 =
  node.childArea(index, vec2(length, length), metrics).along(node.orientation)


proc setFirst(node: var DockNode; first, total: float32; metrics: DockMetrics) =
  let thickness = metrics.thickness.along(node.orientation)
  let free = total - thickness - dockBasis * 2
  let side = node.centralSide

  if side >= 0:
    node.extent = max(if side == 1: first else: total - thickness - first, 0)

  if free > 0:
    node.ratio = clamp((first - dockBasis) / free, 0, 1)


proc resizeGap(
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
      child.resizeGap(near, orientation, before, after, metrics)

    return

  if not node.bordersGap(near, orientation):
    return

  let kept = node.childLength(1 - near, before, metrics)
  let nearBefore = node.childLength(near, before, metrics)
  let nearAfter = max(after - metrics.thickness.along(orientation) - kept, 0)
  node.setFirst(if near == 0: nearAfter else: kept, after, metrics)
  node.children[near].resizeGap(near, orientation, nearBefore, nearAfter, metrics)


proc gapMinimum(node: DockNode; near: int; orientation: Orientation; length: float32; metrics: DockMetrics): float32 =
  if node.kind == dockSplitKind and node.orientation != orientation:
    let first = node.children[0].gapMinimum(near, orientation, length, metrics)
    let second = node.children[1].gapMinimum(near, orientation, length, metrics)
    return max(first, second)

  if node.kind == dockTabsKind or not node.bordersGap(near, orientation):
    return node.minimum(orientation, metrics)

  let kept = node.childLength(1 - near, length, metrics)
  let nearLength = node.childLength(near, length, metrics)
  let nearMinimum = node.children[near].gapMinimum(near, orientation, nearLength, metrics)
  kept + metrics.thickness.along(orientation) + nearMinimum


proc resizeExtent(node: var DockNode; first, total, thickness: float32; minimums: array[2, float32]) =
  let side = node.centralSide
  let wanted = if side == 1: first else: total - thickness - first
  let high = max(total - thickness - minimums[side], 0)
  node.extent = clamp(wanted, min(minimums[1 - side], high), high)


proc resizeRatio(node: var DockNode; first, free: float32; minimums: array[2, float32]) =
  let low = clamp((minimums[0] - dockBasis) / free, 0, 1)
  let high = clamp(1 - (minimums[1] - dockBasis) / free, low, 1)
  node.ratio = clamp((first - dockBasis) / free, low, high)


proc resizeChildren(node: var DockNode; first, total: float32; metrics: DockMetrics) =
  let orientation = node.orientation
  let thickness = metrics.thickness.along(orientation)
  let free = total - thickness - dockBasis * 2

  if free <= 0:
    return

  var before, minimums: array[2, float32]

  for index in 0 .. 1:
    before[index] = node.childLength(index, total, metrics)
    minimums[index] = node.children[index].gapMinimum(1 - index, orientation, before[index], metrics)

  if node.centralSide >= 0 and node.extent > 0:
    node.resizeExtent(first, total, thickness, minimums)
  else:
    node.resizeRatio(first, free, minimums)

  for index in 0 .. 1:
    let after = node.childLength(index, total, metrics)
    node.children[index].resizeGap(1 - index, orientation, before[index], after, metrics)


proc resizeSplit(ui: var Ui; node: var DockNode; handle: Handle; box, splitter: Id; metrics: DockMetrics) =
  let orientation = node.orientation

  if handle.mouseDown:
    ui.grabOffset = ui.mouse.position.along(orientation) - ui.center(splitter, orientation)

  if not handle.held:
    return

  let bounds = ui.previousBounds.getOrDefault(box)
  let thickness = metrics.thickness.along(orientation)
  let first = ui.mouse.position.along(orientation) - ui.grabOffset - bounds.position.along(orientation) - thickness / 2
  node.resizeChildren(first, bounds.size.along(orientation), metrics)


proc moved(ui: Ui): bool =
  let button = ui.mouse.buttons[MouseButton.left]
  length(ui.mouse.position - button.pressPosition) > dockDragSlop


proc doubleClicked(ui: Ui; handle: Handle): bool =
  handle.clicked and not ui.moved and ui.mouse.buttons[MouseButton.left].clicks == 2


proc isEngaged(handle: Handle): bool =
  handle.hovered or handle.held or handle.clicked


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
  let class = dockSplitterClass.orientedClasses(orientation, [])
  var handle = ui.interact(hash((box.id, hash("grip"))), ui.nodes[box.node].style.disabled)
  let barStyle = ui.computeChildStyle(handle, class, [])
  var grip = DockGrip(handle: handle, bar: splitter, path: path, orientation: orientation)

  if handle.isEngaged:
    var resting = Handle(id: handle.id)
    grip.idle = ui.computeChildStyle(resting, class, [])

  ui.resizeSplit(node, handle, box.id, splitter, metrics)
  ui.openNode(frame, node.children[0], path & 0, node.childSizing(0, path), node.childArea(0, area, metrics), metrics)
  let bar = ui.openBox(splitter, "", class, [], false)
  ui.nodes[bar.node].style = barStyle
  ui.nodes[bar.node].states = handle.statesOf(barStyle)
  ui.closeBox(bar)
  grip.node = bar.node
  frame.grips.add grip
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
  var handle = ui.interact(hash((id, hash("grip"))), ui.nodes[frame.root.node].style.disabled)
  let computed = ui.computeStyle(handle, class, [], style, {})
  var grip = DockGrip(handle: handle, bar: id, edge: edge, orientation: edge.orientation)

  if handle.isEngaged:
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


proc openGrip(ui: var Ui; grip: var DockGrip) =
  let axis = ord(grip.orientation)
  var size = ui.previousBounds.getOrDefault(grip.bar).size

  if size[axis] <= 0:
    return

  size[axis] += dockGripReach * 2
  var handle = grip.handle
  let computed = ui.computeStyle(handle, [], [], [width(size.x), height(size.y)], {})
  handle.node = ui.openFloating(handle, [], computed)
  let center = Anchor(kind: boxAnchor, target: grip.bar, fraction: vec2(0.5, 0.5))
  ui.nodes[handle.node].placement = placement(center, vec2(0.5, 0.5), pinned = true)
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


proc boxLength(ui: Ui; frame: DockFrame; path: seq[int]; orientation: Orientation): float32 =
  ui.boxBounds(frame, path).size.along(orientation)


proc roomierSide(ui: Ui; frame: DockFrame; node: DockNode; path: seq[int]): int =
  if node.centralSide >= 0:
    return node.centralSide

  let first = ui.boxLength(frame, path & 0, node.orientation)
  let second = ui.boxLength(frame, path & 1, node.orientation)
  if first > second: 0 else: 1


proc isGapAlong(root: var DockNode; path: seq[int]; orientation: Orientation): bool =
  root.nodeAt(path).gap and root.nodeAt(path[0 .. ^2]).orientation == orientation


proc splitterChange(
  ui: Ui;
  frame: DockFrame;
  root: var DockNode;
  grip: DockGrip;
  controls: seq[ClipRect]
): DockGapChange =
  let path = grip.path
  let node = root.nodeAt(path)
  let orientation = grip.orientation
  var sectioned: array[2, bool]
  var borders: array[2, DockBorder]

  for side in 0 .. 1:
    sectioned[side] = ui.isSectioned(frame, node.children[side], path & side, orientation, 1 - side)

  let point = ui.pointed(grip, sectioned, controls)

  for side in 0 .. 1:
    let start = DockBorder(path: path & side, section: path & side)
    let whole = point.whole or side != point.side
    borders[side] = ui.borderAt(frame, node.children[side], start, orientation, 1 - side, whole)

  for side in [point.side, 1 - point.side]:
    if root.isGapAlong(borders[side].path, orientation):
      let partial = borders[side].section != path & side
      return DockGapChange(
        found: true, removes: true, partial: partial, path: borders[side].path, section: borders[side].section
      )

  if ui.isBlank(frame, borders[0].path) or ui.isBlank(frame, borders[1].path):
    return

  let side = if point.whole: ui.roomierSide(frame, node, path) else: point.side
  let section = if point.whole: path & side else: borders[side].section
  DockGapChange(
    found: true, partial: not point.whole, path: section, section: section, orientation: orientation, side: 1 - side
  )


proc edgeChange(
  ui: Ui;
  frame: DockFrame;
  root: DockNode;
  grip: DockGrip;
  controls: seq[ClipRect]
): DockGapChange =
  let near = grip.edge.side
  let orientation = grip.orientation
  var sectioned: array[2, bool]
  sectioned[1 - near] = ui.isSectioned(frame, root, @[], orientation, near)
  let point = ui.pointed(grip, sectioned, controls)
  let border = ui.borderAt(frame, root, DockBorder(), orientation, near, point.whole)

  if ui.isBlank(frame, border.path):
    return

  DockGapChange(
    found: true,
    partial: not point.whole,
    path: border.section,
    section: border.section,
    orientation: orientation,
    side: near
  )


proc lightSection(ui: var Ui; frame: DockFrame; grip: DockGrip; path: seq[int]) =
  let axis = ord(grip.orientation)
  let root = ui.previousBounds.getOrDefault(frame.id).position
  let bar = ui.previousBounds.getOrDefault(grip.bar)
  let section = ui.boxBounds(frame, path)
  var size = section.size
  var offset = section.position - root
  size[axis] = bar.size[axis]
  offset[axis] = bar.position[axis] - root[axis]

  var style = ui.nodes[grip.node].style
  style.width = size.x.pixels
  style.height = size.y.pixels
  style.clickThrough = true
  let light = Handle(id: hash((grip.bar, hash("section"))))
  let class = ui.nodes[grip.node].classes
  let node = ui.openFloating(light, class, style)
  ui.nodes[node].placement = placement(frame.root.anchor(vec2(0, 0), offset), vec2(0, 0), pinned = true)
  ui.closeBox(light)


proc lightBar(ui: var Ui; frame: DockFrame; grip: DockGrip; change: DockGapChange) =
  let splits = grip.edge == centerDrop
  let dragged = grip.handle.held and ui.moved
  let whole = if splits: dragged or not change.partial else: change.found and not change.partial

  if whole:
    return

  if change.partial:
    ui.lightSection(frame, grip, change.section)

  ui.nodes[grip.node].style = grip.idle


proc engageGrip(ui: var Ui; frame: var DockFrame; root: var DockNode; grip: DockGrip; controls: seq[ClipRect]) =
  let splits = grip.edge == centerDrop
  var change: DockGapChange

  if splits:
    change = ui.splitterChange(frame, root, grip, controls)
  else:
    change = ui.edgeChange(frame, root, grip, controls)

  ui.lightBar(frame, grip, change)

  if not splits and change.found and grip.handle.hovered and grip.handle.node > 0:
    ui.defaultCursor(grip.handle.node, pointerCursor)

  if change.found and ui.doubleClicked(grip.handle):
    frame.gapChanges.add change


proc openGrips(ui: var Ui; frame: var DockFrame; root: var DockNode) =
  let controls = ui.controls(frame)
  let covered = ui.overControl(controls)

  for grip in frame.grips.mitems:
    if grip.handle.held or not covered:
      ui.openGrip(grip)

  for grip in frame.grips:
    if grip.handle.isEngaged:
      ui.engageGrip(frame, root, grip, controls)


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
  let metrics = ui.dockMetrics
  ui.openNode(frame, layout.root, @[], sizing(@[], 1, horizontal), area, metrics)
  ui.openEdges(frame, layout.root, area, metrics)
  ui.openGrips(frame, layout.root)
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
  node.kind == dockTabsKind and node.tabs.len == 0 and not node.central and not node.gap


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
    return not node.central and not node.gap and not frame.showsTab(path)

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


proc insertGap(node: var DockNode; orientation: Orientation; index: int; length: float32; metrics: DockMetrics) =
  let thickness = metrics.thickness.along(orientation)
  let room = length - thickness - node.minimum(orientation, metrics)

  if room < metrics.gap.along(orientation):
    return

  let extent = min(dockGapExtent, room)
  let first = if index == 0: extent else: length - thickness - extent
  let old = node

  if index == 0:
    node = dockSplit(orientation, 0, dockGap(), old)
  else:
    node = dockSplit(orientation, 1, old, dockGap())

  node.setFirst(first, length, metrics)


proc removeGap(layout: var DockLayout; path: seq[int]) =
  let parent = addr layout.root.nodeAt(path[0 .. ^2])
  let kept = parent.children[1 - path[^1]]
  parent[] = kept


proc changeGap(ui: var Ui; layout: var DockLayout; frame: DockFrame; change: DockGapChange) =
  if change.removes:
    layout.removeGap(change.path)
    return

  let length = ui.boxLength(frame, change.path, change.orientation)
  layout.root.nodeAt(change.path).insertGap(change.orientation, change.side, length, ui.dockMetrics)


proc closeDockSpace*(ui: var Ui; layout: var DockLayout): Handle {.discardable.} =
  var frame = ui.dockFrames.pop()
  ui.collapse(frame, layout.root, @[])
  ui.unpaintEmpty(frame)

  for leaf in frame.leaves.mitems:
    ui.settle(leaf, layout)

  ui.showTargets(frame)

  for change in frame.gapChanges:
    ui.changeGap(layout, frame, change)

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

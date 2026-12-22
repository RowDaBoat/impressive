{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import vmath
import style
import text
import curve

type
  NodeKind* = enum
    boxNode, lineNode, floatingNode

  Placement* = object
    target*: Anchor
    pivot*: Vec2
    pinned*: bool

  TextSpan* = object
    first*, last*: int
    style*: ComputedStyle

  Node* = object
    kind*: NodeKind
    id*: Hash
    parent*: int
    firstChild*, lastChild*, next*: int
    text*: string
    classes*: seq[Class]
    shape*: TextShape
    lines*: seq[TextLine]
    spans*: seq[TextSpan]
    textSize*: Vec2
    textPosition*: Vec2
    style*: ComputedStyle
    states*: set[PropertyKind]
    knots*: seq[Knot]
    placement*: Placement
    layer*: bool
    detached*: bool
    window*: bool
    expandedSize*: Vec2
    modal*: bool
    centered*: bool
    origin*: Vec2
    order*: int
    grip*: float32
    measured: Vec2
    wraps: bool
    shaped: bool
    shapedWidth: float32
    sized: bool
    sizedLimit: float32
    position*, size*: Vec2
    scroll*: Vec2
    scrollable*: bool
    scrollPort*: Hash
    content*: Vec2

  Item = object
    node: int
    main, cross: float32
    marginMainStart, marginMainEnd: float32
    marginCrossStart, marginCrossEnd: float32
    align: Align
    explicitCross: bool
    grow, shrink: float32
    minMain, maxMain: float32
    minCross, maxCross: float32

  Span = object
    high: Vec2
    snappedHigh: Vec2

const noNode = -1


proc newNode*(
  id: Hash;
  parent: int;
  text: string;
  classes: openArray[Class];
  shape: TextShape;
  style: ComputedStyle
): Node =
  Node(
    id: id,
    parent: parent,
    firstChild: noNode,
    lastChild: noNode,
    next: noNode,
    text: text,
    classes: @classes,
    shape: shape,
    style: style
  )


proc append*(nodes: var seq[Node]; node: Node): int =
  result = nodes.len
  nodes.add node
  let parent = node.parent

  if parent != noNode:
    if nodes[parent].lastChild == noNode:
      nodes[parent].firstChild = result
    else:
      nodes[nodes[parent].lastChild].next = result

    nodes[parent].lastChild = result


iterator children(nodes: seq[Node]; index: int): int =
  var child = nodes[index].firstChild

  while child != noNode:
    if nodes[child].kind == boxNode:
      yield child

    child = nodes[child].next


iterator flowChildren(nodes: seq[Node]; index: int): int =
  for child in nodes.children(index):
    if not nodes[child].style.overlap:
      yield child


iterator overlapChildren(nodes: seq[Node]; index: int): int =
  for child in nodes.children(index):
    if nodes[child].style.overlap:
      yield child


proc main(v: Vec2; direction: Direction): float32 =
  if direction == row: v.x else: v.y


proc cross(v: Vec2; direction: Direction): float32 =
  if direction == row: v.y else: v.x


proc axes(main, cross: float32; direction: Direction): Vec2 =
  if direction == row: vec2(main, cross) else: vec2(cross, main)


proc insetStart(style: ComputedStyle): Vec2 =
  vec2(style.padding.left + style.border, style.padding.top + style.border)


proc insetTotal*(style: ComputedStyle): Vec2 =
  vec2(
    style.padding.left + style.padding.right + style.border * 2,
    style.padding.top + style.padding.bottom + style.border * 2
  )


proc bounded*(length, minimum, maximum: float32): float32 =
  let upper = if maximum > 0: max(maximum, minimum) else: Inf
  clamp(length, minimum, upper)


proc limited*(style: ComputedStyle; size: Vec2): Vec2 =
  vec2(size.x.bounded(style.minWidth, style.maxWidth), size.y.bounded(style.minHeight, style.maxHeight))


proc marginTotal(style: ComputedStyle): Vec2 =
  vec2(style.margin.left + style.margin.right, style.margin.top + style.margin.bottom)


proc mainExtent(node: Node; direction: Direction): float32 =
  let length = max(node.measured.main(direction), node.style.minSize)
  length + node.style.marginTotal.main(direction)


proc item(nodes: seq[Node]; child: int; parent: ComputedStyle): Item =
  let direction = parent.direction
  let style {.cursor.} = nodes[child].style
  let margin = style.margin
  result = Item(
    node: child,
    main: nodes[child].measured.main(direction),
    cross: nodes[child].measured.cross(direction),
    align: if style.alignSelf == inherit: parent.align else: style.alignSelf,
    grow: style.grow,
    shrink: style.shrink
  )

  if direction == row:
    result.marginMainStart = margin.left
    result.marginMainEnd = margin.right
    result.marginCrossStart = margin.top
    result.marginCrossEnd = margin.bottom
    result.explicitCross = style.height > 0
    result.minMain = style.minWidth
    result.maxMain = style.maxWidth
    result.minCross = style.minHeight
    result.maxCross = style.maxHeight
  else:
    result.marginMainStart = margin.top
    result.marginMainEnd = margin.bottom
    result.marginCrossStart = margin.left
    result.marginCrossEnd = margin.right
    result.explicitCross = style.width > 0
    result.minMain = style.minHeight
    result.maxMain = style.maxHeight
    result.minCross = style.minWidth
    result.maxCross = style.maxWidth

  result.minMain = max(result.minMain, style.minSize)


proc crossOverflow(style: ComputedStyle): Overflow =
  if style.direction == row:
    return style.verticalOverflow

  style.horizontalOverflow


proc mainOverflow(style: ComputedStyle): Overflow =
  if style.direction == row:
    return style.horizontalOverflow

  style.verticalOverflow


proc distribute(items: var seq[Item]; available, gap: float32; fits: bool): float32 =
  if items.len == 0:
    return available

  var used = gap * float32(items.len - 1)
  var totalGrow, totalShrink: float32

  for item in items:
    let shrink = if fits: max(item.shrink, 1) else: item.shrink
    used += item.main + item.marginMainStart + item.marginMainEnd
    totalGrow += item.grow
    totalShrink += shrink * item.main

  result = available - used

  if result > 0 and totalGrow > 0:
    for item in items.mitems:
      item.main += result * item.grow / totalGrow

    result = 0
  elif result < 0 and totalShrink > 0:
    for item in items.mitems:
      let shrink = if fits: max(item.shrink, 1) else: item.shrink
      item.main = max(0'f32, item.main + result * shrink * item.main / totalShrink)

    result = 0

  for item in items.mitems:
    item.main = item.main.bounded(item.minMain, item.maxMain)

  result = max(result, 0)


proc shapeLines(nodes: var seq[Node]; index: int; width: float32) =
  if nodes[index].shaped and nodes[index].shapedWidth == width:
    return

  nodes[index].shaped = true
  nodes[index].shapedWidth = width
  let style {.cursor.} = nodes[index].style
  let lines = nodes[index].shape.wrapLines(width, style.wrap, style.maxLines, style.ellipsis)
  let size = nodes[index].shape.size(lines)
  nodes[index].lines = lines
  nodes[index].textSize = vec2(size.width, size.height)


proc textItem(node: Node): Item =
  let direction = node.style.direction
  let align = if node.style.align in {inherit, stretch}: Align.start else: node.style.align
  Item(
    node: noNode,
    main: node.textSize.main(direction),
    cross: node.textSize.cross(direction),
    align: align,
    explicitCross: true
  )


proc measure(nodes: var seq[Node]; index: int; available: float32; assigned = false)


proc widened(nodes: seq[Node]; item: Item): bool =
  let width = nodes[item.node].style.width
  width > 0 and item.main > width


proc rewraps(nodes: seq[Node]; item: Item): bool =
  if item.node == noNode or not nodes[item.node].wraps:
    return false

  item.main < nodes[item.node].measured.x or nodes.widened(item)


proc measureChild(nodes: var seq[Node]; child: int; limit: float32) =
  nodes.measure(child, limit - nodes[child].style.marginTotal.x)


proc remeasureWrapped(nodes: var seq[Node]; item: Item; limit: float32) =
  if item.node == noNode:
    return

  if nodes.rewraps(item):
    nodes.measure(item.node, item.main, nodes.widened(item))
  elif not nodes[item.node].sized:
    nodes.measureChild(item.node, limit)


proc remeasureWrapped(nodes: var seq[Node]; items: seq[Item]; limit: float32) =
  for item in items:
    nodes.remeasureWrapped(item, limit)


proc sizedByWidth(node: Node): bool =
  node.wraps and node.style.width > 0 and not node.style.overlap


proc deferMeasure(nodes: var seq[Node]; child: int) =
  let style {.cursor.} = nodes[child].style
  nodes[child].sized = false
  nodes[child].measured = style.limited(vec2(style.width, 0))


proc measureChildren(nodes: var seq[Node]; index: int; limit: float32; distributes: bool) =
  for child in nodes.children(index):
    if distributes and nodes[child].sizedByWidth:
      nodes.deferMeasure(child)
    else:
      nodes.measureChild(child, limit)


proc isSized(node: Node; limit: float32): bool =
  node.sized and (not node.wraps or node.sizedLimit == limit)


proc measure(nodes: var seq[Node]; index: int; available: float32; assigned = false) =
  let style {.cursor.} = nodes[index].style
  let direction = style.direction
  let outer = if style.width > 0 and not assigned: style.width else: available
  let capped = if style.maxWidth > 0: min(outer, style.maxWidth) else: outer
  let limit = max(capped - style.insetTotal.x, 0)

  if nodes[index].isSized(limit):
    return

  nodes[index].sized = true
  nodes[index].sizedLimit = limit
  let distributes = nodes[index].wraps and direction == row and limit < Inf

  if nodes[index].text.len > 0:
    nodes.shapeLines(index, if style.wrap: limit else: Inf)

  nodes.measureChildren(index, limit, distributes)

  if distributes:
    var items: seq[Item]

    for child in nodes.flowChildren(index):
      items.add nodes.item(child, style)

    if nodes[index].text.len > 0:
      items.add nodes[index].textItem

    discard items.distribute(limit, style.gap, style.mainOverflow == fit)
    nodes.remeasureWrapped(items, limit)

  var mainSum, crossMax: float32
  var count = 0

  if nodes[index].text.len > 0:
    mainSum += nodes[index].textSize.main(direction)
    crossMax = max(crossMax, nodes[index].textSize.cross(direction))
    inc count

  for child in nodes.flowChildren(index):
    let outer = nodes[child].measured + nodes[child].style.marginTotal
    mainSum += nodes[child].mainExtent(direction)
    crossMax = max(crossMax, outer.cross(direction))
    inc count

  if count > 1:
    mainSum += style.gap * float32(count - 1)

  var measured = axes(mainSum, crossMax, direction) + style.insetTotal

  if style.horizontalOverflow == fit: measured.x = 0
  if style.verticalOverflow == fit: measured.y = 0
  if style.width > 0: measured.x = style.width
  if style.height > 0: measured.y = style.height
  nodes[index].measured = style.limited(measured)


proc arrange(nodes: var seq[Node]; index: int; position, size: Vec2)


proc overlapSpan(align: Align; explicit, measured, available, marginStart, marginEnd: float32): (float32, float32) =
  let room = max(available - marginStart - marginEnd, 0)
  var length = measured

  if explicit > 0:
    length = explicit
  elif align in {inherit, stretch}:
    length = room

  let offset =
    case align
    of Align.center: (room - length) / 2
    of Align.finish: room - length
    else: 0'f32

  (marginStart + offset, length)


proc arrangeOverlap(nodes: var seq[Node]; child: int; position, size: Vec2) =
  let style {.cursor.} = nodes[child].style
  let measured = nodes[child].measured
  let horizontal = overlapSpan(style.alignSelf, style.width, measured.x, size.x, style.margin.left, style.margin.right)
  let vertical = overlapSpan(style.alignSelf, style.height, measured.y, size.y, style.margin.top, style.margin.bottom)
  nodes.arrange(child, position + vec2(horizontal[0], vertical[0]), vec2(horizontal[1], vertical[1]))


proc arrangeOverlaps(nodes: var seq[Node]; index: int) =
  let border = nodes[index].style.border
  let position = nodes[index].position + vec2(border, border)
  let size = max(nodes[index].size - vec2(border, border) * 2, vec2(0, 0))

  for child in nodes.overlapChildren(index):
    nodes.arrangeOverlap(child, position, size)


proc stretchCross(node: Node; item: Item; available: float32): float32 =
  if node.scrollable and node.style.crossOverflow != fit:
    return max(available, item.cross)

  max(0'f32, available)


proc justifySpacing(justify: Justify; free: float32; count: int): tuple[lead, between: float32] =
  let total = count.float32

  case justify
  of Justify.start: discard
  of Justify.center: result.lead = free / 2
  of Justify.finish: result.lead = free
  of spaceBetween:
    if count > 1: result.between = free / (total - 1)
  of spaceAround:
    result.between = free / total
    result.lead = result.between / 2
  of spaceEvenly:
    result.between = free / (total + 1)
    result.lead = result.between


proc arrangeItem(
  nodes: var seq[Node];
  index: int;
  item: Item;
  cursor: float32;
  origin: Vec2;
  crossAvailable: float32
): Vec2 =
  let direction = nodes[index].style.direction
  var itemCross = item.cross
  let crossMargins = item.marginCrossStart + item.marginCrossEnd

  if item.align == stretch and not item.explicitCross:
    itemCross = nodes[index].stretchCross(item, crossAvailable - crossMargins)

  if nodes[index].style.crossOverflow == fit:
    itemCross = min(itemCross, max(crossAvailable - crossMargins, 0))

  itemCross = itemCross.bounded(item.minCross, item.maxCross)
  let crossOffset =
    case item.align
    of Align.center: item.marginCrossStart + (crossAvailable - itemCross - crossMargins) / 2
    of Align.finish: crossAvailable - itemCross - item.marginCrossEnd
    else: item.marginCrossStart
  let itemPosition = origin + axes(cursor + item.marginMainStart, crossOffset, direction)

  if item.node == noNode:
    nodes[index].textPosition = itemPosition
  else:
    nodes.arrange(item.node, itemPosition, axes(item.main, itemCross, direction))

  let mainEnd = cursor + item.marginMainStart + item.main + item.marginMainEnd
  let crossEnd = crossOffset + itemCross + item.marginCrossEnd
  axes(mainEnd, crossEnd, direction)


proc arrange(nodes: var seq[Node]; index: int; position, size: Vec2) =
  nodes[index].position = position
  nodes[index].size = size
  let style {.cursor.} = nodes[index].style
  let direction = style.direction
  let contentPosition = position + style.insetStart - nodes[index].scroll
  let contentSize = max(size - style.insetTotal, vec2(0, 0))
  nodes[index].content = style.insetTotal
  let available = contentSize.main(direction)
  let crossAvailable = contentSize.cross(direction)

  var items: seq[Item]

  if nodes[index].text.len > 0:
    nodes.shapeLines(index, contentSize.x)
    items.add nodes[index].textItem

  for child in nodes.flowChildren(index):
    items.add nodes.item(child, style)

  nodes.arrangeOverlaps(index)

  if items.len == 0:
    return

  let free = items.distribute(available, style.gap, style.mainOverflow == fit)
  let (lead, between) = justifySpacing(style.justify, free, items.len)
  var cursor = lead
  var extent: Vec2

  for item in items:
    extent = max(extent, nodes.arrangeItem(index, item, cursor, contentPosition, crossAvailable))
    cursor += item.marginMainStart + item.main + item.marginMainEnd + style.gap + between

  nodes[index].content = extent + style.insetTotal


proc markWrapping(nodes: var seq[Node]; index: int) =
  let parent = nodes[index].parent

  if nodes[index].text.len > 0 and nodes[index].style.wrap:
    nodes[index].wraps = true

  if nodes[index].wraps and nodes[index].kind == boxNode and parent != noNode:
    nodes[parent].wraps = true


proc markWrapping(nodes: var seq[Node]) =
  for index in countdown(nodes.high, 0):
    nodes.markWrapping(index)


proc layout*(nodes: var seq[Node]; size: Vec2) =
  if nodes.len == 0:
    return

  nodes.markWrapping()
  nodes.measure(0, size.x)
  nodes.arrange(0, vec2(0, 0), size)


proc snapped*(value, scale: float32): float32 =
  round(value * scale) / scale


proc snapped*(point: Vec2; scale: float32): Vec2 =
  vec2(point.x.snapped(scale), point.y.snapped(scale))


proc snappedEdge(edge, parentHigh, parentSnappedHigh, shift, scale: float32): float32 =
  let gap = parentHigh - edge

  if abs(gap) < 1 / scale:
    return parentSnappedHigh - gap.snapped(scale)

  (edge + shift).snapped(scale)


proc snappedHigh(high: Vec2; parent: Span; shift: Vec2; scale: float32): Vec2 =
  vec2(
    snappedEdge(high.x, parent.high.x, parent.snappedHigh.x, shift.x, scale),
    snappedEdge(high.y, parent.high.y, parent.snappedHigh.y, shift.y, scale)
  )


proc snapToPixels*(nodes: var seq[Node]; scale: float32) =
  var shifts = newSeq[Vec2](nodes.len)
  var spans = newSeq[Span](nodes.len)

  for index, node in nodes.mpairs:
    let inherited = index > 0 and node.kind != floatingNode
    let shift = if inherited: shifts[node.parent] else: vec2(0, 0)
    let position = node.position + shift
    let original = node.position + node.size
    let low = position.snapped(scale)
    let anchored = if inherited: original.snappedHigh(spans[node.parent], shift, scale) else: original.snapped(scale)
    let high = max(anchored, low)
    let contentHigh = (position + node.content).snapped(scale)
    spans[index] = Span(high: original, snappedHigh: high)
    shifts[index] = low - node.position
    node.textPosition += shifts[index]
    node.content = contentHigh - low
    node.position = low
    node.size = high - low


proc measureFloating*(nodes: var seq[Node]; index: int; available: float32): Vec2 =
  nodes.measure(index, available)
  nodes[index].measured


proc arrangeFloating*(nodes: var seq[Node]; index: int; position, size: Vec2) =
  nodes.arrange(index, position, size)


{.pop.}

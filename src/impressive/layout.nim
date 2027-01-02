{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/options
import vmath
import style
import text
import curve
import gizmoscene

type
  NodeKind* = enum
    boxNode, lineNode, floatingNode, gizmoNode, gripNode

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
    alignedWidth*: float32
    textPosition*: Vec2
    style*: ComputedStyle
    states*: set[PropertyKind]
    knots*: seq[Knot]
    gizmos*: GizmoScene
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
    relativeChildren: bool
    settles: bool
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
    minMain, minCross: float32
    maxMain, maxCross: float32 = Inf

  WidthRange = object
    length: Length
    minimum, maximum: float32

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


proc leavesFlow(style: ComputedStyle): bool {.inline.} =
  style.overlap or style.anchored.isSome


iterator flowChildren(nodes: seq[Node]; index: int): int =
  for child in nodes.children(index):
    if not nodes[child].style.leavesFlow:
      yield child


iterator overlapChildren(nodes: seq[Node]; index: int): int =
  for child in nodes.children(index):
    if nodes[child].style.leavesFlow:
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
  clamp(length, minimum, max(maximum, minimum))


proc limited*(style: ComputedStyle; size: Vec2): Vec2 =
  vec2(
    size.x.bounded(style.minWidth.pixelsOr(0), style.maxWidth.pixelsOr(Inf)),
    size.y.bounded(style.minHeight.pixelsOr(0), style.maxHeight.pixelsOr(Inf))
  )


proc marginTotal(style: ComputedStyle): Vec2 =
  vec2(style.margin.left + style.margin.right, style.margin.top + style.margin.bottom)


proc isRelative(length: Length): bool =
  length.unit == Unit.percent


proc isFixed(length: Length): bool =
  length.unit == Unit.pixels


proc resolved(length: Length; base, margin: float32): Length =
  if not length.isRelative:
    return length

  pixels(base * length.amount / 100 - margin)


proc resolve(style: var ComputedStyle; base, margin: Vec2) =
  style.width = style.width.resolved(base.x, margin.x)
  style.height = style.height.resolved(base.y, margin.y)
  style.minWidth = style.minWidth.resolved(base.x, margin.x)
  style.maxWidth = style.maxWidth.resolved(base.x, margin.x)
  style.minHeight = style.minHeight.resolved(base.y, margin.y)
  style.maxHeight = style.maxHeight.resolved(base.y, margin.y)


proc resolveOnScreen*(style: var ComputedStyle; screen: Vec2) =
  style.resolve(screen, vec2(0, 0))


proc followsWidth(style: ComputedStyle): bool =
  style.aspectRatio.isSome and style.height == auto


proc followHeight(style: var ComputedStyle) =
  if style.aspectRatio.isNone or style.width != auto or not style.height.isFixed:
    return

  let height = style.height.amount.bounded(style.minHeight.pixelsOr(0), style.maxHeight.pixelsOr(Inf))
  style.width = pixels(height * style.aspectRatio.get)


proc hasRelativeWidths(style: ComputedStyle): bool =
  style.width.isRelative or style.minWidth.isRelative or style.maxWidth.isRelative


proc resolveWidths(style: ComputedStyle; base: float32): WidthRange =
  let margin = style.margin.left + style.margin.right
  WidthRange(
    length: style.width.resolved(base, margin),
    minimum: style.minWidth.resolved(base, margin).pixelsOr(0),
    maximum: style.maxWidth.resolved(base, margin).pixelsOr(Inf)
  )


proc resolveWidths(node: var Node; base: float32) =
  if not node.style.hasRelativeWidths:
    return

  let widths = node.style.resolveWidths(base)
  let margin = node.style.margin.left + node.style.margin.right
  node.style.width = widths.length
  node.style.minWidth = node.style.minWidth.resolved(base, margin)
  node.style.maxWidth = node.style.maxWidth.resolved(base, margin)
  node.measured.x = widths.length.pixelsOr(node.measured.x).bounded(widths.minimum, widths.maximum)


proc hasRelativeHeights(style: ComputedStyle): bool =
  style.height.isRelative or style.minHeight.isRelative or style.maxHeight.isRelative


proc hasRelativeSizes(style: ComputedStyle): bool =
  style.hasRelativeWidths or style.hasRelativeHeights


proc tracksWidth(style: ComputedStyle): bool =
  style.width.isRelative or style.width.isFixed and style.hasRelativeWidths


proc resolveSizes(node: var Node; base: Vec2) =
  if not node.style.hasRelativeSizes:
    return

  let followsHeight = node.style.height.isRelative
  node.style.resolve(base, node.style.marginTotal)

  if followsHeight:
    node.style.followHeight()

  let width = node.style.width.pixelsOr(node.measured.x)
  let height = node.style.height.pixelsOr(node.measured.y)
  node.measured = node.style.limited(vec2(width, height))


proc resolveRatio(node: var Node; base: float32) =
  if node.style.aspectRatio.isNone or node.style.width != auto or not node.style.height.isRelative:
    return

  let margin = node.style.margin.top + node.style.margin.bottom
  node.style.height = node.style.height.resolved(base, margin)
  node.style.followHeight()
  node.measured = node.style.limited(vec2(node.style.width.pixelsOr(0), node.style.height.pixelsOr(0)))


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
    result.explicitCross = style.height.isFixed
    result.minMain = style.minWidth.pixelsOr(0)
    result.maxMain = style.maxWidth.pixelsOr(Inf)
    result.minCross = style.minHeight.pixelsOr(0)
    result.maxCross = style.maxHeight.pixelsOr(Inf)
  else:
    result.marginMainStart = margin.top
    result.marginMainEnd = margin.bottom
    result.marginCrossStart = margin.left
    result.marginCrossEnd = margin.right
    result.explicitCross = style.width.isFixed
    result.minMain = style.minHeight.pixelsOr(0)
    result.maxMain = style.maxHeight.pixelsOr(Inf)
    result.minCross = style.minWidth.pixelsOr(0)
    result.maxCross = style.maxWidth.pixelsOr(Inf)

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


proc lineHeightOr*(style: ComputedStyle; natural: float32): float32 =
  case style.lineHeight.unit
  of Unit.auto: natural
  of Unit.pixels: style.lineHeight.amount
  of Unit.percent: max(style.lineHeight.amount * style.fontSize / 100, 0)


proc styledLines*(shape: TextShape; style: ComputedStyle; width: float32): seq[TextLine] =
  result = shape.wrapLines(width, style.wrap, style.maxLines, style.ellipsis)

  if style.lineHeight.unit != Unit.auto:
    shape.space(result, style.lineHeightOr(0))


proc shapeLines(nodes: var seq[Node]; index: int; width: float32) =
  if nodes[index].shaped and nodes[index].shapedWidth == width:
    return

  nodes[index].shaped = true
  nodes[index].shapedWidth = width
  let style {.cursor.} = nodes[index].style
  let lines = nodes[index].shape.styledLines(style, width)
  let size = nodes[index].shape.size(lines)
  nodes[index].lines = lines
  nodes[index].textSize = vec2(size.width, size.height)


proc lineStart*(textAlign: TextAlign; available, width: float32): float32 =
  let room = max(available - width, 0)

  case textAlign
  of TextAlign.auto, TextAlign.left: 0'f32
  of TextAlign.center: room / 2
  of TextAlign.right: room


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


proc besideChildren(nodes: seq[Node]; index: int): bool =
  if nodes[index].style.direction == column:
    return false

  for child in nodes.flowChildren(index):
    return true


proc alignedTextItem(nodes: var seq[Node]; index: int; width: float32): Item =
  result = nodes[index].textItem
  nodes[index].alignedWidth = nodes[index].textSize.x

  if nodes[index].style.textAlign == TextAlign.auto or nodes.besideChildren(index):
    return

  nodes[index].alignedWidth = width
  let extent = max(width, nodes[index].textSize.x)

  if nodes[index].style.direction == row:
    result.main = extent
  else:
    result.cross = extent
    result.align = Align.start


proc measure(nodes: var seq[Node]; index: int; available: float32; assigned = false)


proc widened(nodes: seq[Node]; item: Item): bool =
  let width = nodes[item.node].style.width
  width.isFixed and item.main > width.amount


proc rewraps(nodes: seq[Node]; item: Item): bool =
  if item.node == noNode or not nodes[item.node].wraps:
    return false

  if nodes[item.node].style.tracksWidth:
    return true

  item.main < nodes[item.node].measured.x or nodes.widened(item)


proc measureChild(nodes: var seq[Node]; child: int; limit: float32) =
  nodes.measure(child, limit - nodes[child].style.marginTotal.x)


proc measureRelative(nodes: var seq[Node]; child: int; base: float32) =
  let widths = nodes[child].style.resolveWidths(base)
  let available = widths.length.pixelsOr(base - nodes[child].style.marginTotal.x)
  nodes.measure(child, available.bounded(widths.minimum, widths.maximum), true)


proc remeasureWrapped(nodes: var seq[Node]; item: Item; limit: float32) =
  if item.node == noNode:
    return

  if nodes.rewraps(item):
    let assigned = nodes.widened(item) or nodes[item.node].style.tracksWidth
    nodes.measure(item.node, item.main, assigned)
  elif not nodes[item.node].sized:
    nodes.measureChild(item.node, limit)


proc remeasureWrapped(nodes: var seq[Node]; items: seq[Item]; limit: float32) =
  for item in items:
    nodes.remeasureWrapped(item, limit)


proc sizedByWidth(node: Node): bool =
  node.wraps and node.style.width.isFixed and not node.style.leavesFlow


proc deferMeasure(nodes: var seq[Node]; child: int) =
  let style {.cursor.} = nodes[child].style
  nodes[child].sized = false
  nodes[child].measured = style.limited(vec2(style.width.pixelsOr(0), 0))


proc gapTotal(nodes: seq[Node]; index: int): float32 =
  var count = if nodes[index].text.len > 0: 1 else: 0

  for child in nodes.flowChildren(index):
    inc count

  nodes[index].style.gap * float32(max(count - 1, 0))


proc relativeBase(nodes: seq[Node]; index: int; content: Vec2): Vec2 =
  if not nodes[index].relativeChildren:
    return content

  let direction = nodes[index].style.direction
  content - axes(nodes.gapTotal(index), 0, direction)


proc overlapBase(node: Node; content: float32): float32 =
  content + node.style.padding.left + node.style.padding.right


proc measureChildren(nodes: var seq[Node]; index: int; limit, base: float32; distributes: bool) =
  for child in nodes.children(index):
    if nodes[child].style.hasRelativeWidths:
      nodes.measureRelative(child, if nodes[child].style.leavesFlow: nodes[index].overlapBase(limit) else: base)
    elif distributes and nodes[child].sizedByWidth:
      nodes.deferMeasure(child)
    else:
      nodes.measureChild(child, limit)


proc measuredItem(nodes: seq[Node]; child: int; parent: ComputedStyle; base: float32): Item =
  result = nodes.item(child, parent)
  let style {.cursor.} = nodes[child].style

  if not style.hasRelativeWidths:
    return

  let widths = style.resolveWidths(base)
  result.minMain = max(widths.minimum, style.minSize)
  result.maxMain = widths.maximum

  if widths.length.isFixed:
    result.main = widths.length.amount.bounded(widths.minimum, widths.maximum)


proc isSized(node: Node; limit: float32): bool =
  node.sized and (not node.wraps or node.sizedLimit == limit)


proc hugged(nodes: seq[Node]; index: int): Vec2 =
  let style {.cursor.} = nodes[index].style
  let direction = style.direction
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

  result = axes(mainSum, crossMax, direction) + style.insetTotal

  if style.horizontalOverflow == fit: result.x = 0
  if style.verticalOverflow == fit: result.y = 0
  result.x = style.width.pixelsOr(result.x)
  result.y = style.height.pixelsOr(result.y)
  result = style.limited(result)


proc measure(nodes: var seq[Node]; index: int; available: float32; assigned = false) =
  let style {.cursor.} = nodes[index].style
  let direction = style.direction
  let outer = if assigned: available else: style.width.pixelsOr(available)
  let capped = min(outer, style.maxWidth.pixelsOr(Inf))
  let limit = max(capped - style.insetTotal.x, 0)

  if nodes[index].isSized(limit):
    return

  nodes[index].sized = true
  nodes[index].sizedLimit = limit
  let distributes = nodes[index].wraps and direction == row and limit < Inf

  if nodes[index].text.len > 0:
    nodes.shapeLines(index, if style.wrap: limit else: Inf)

  let base = nodes.relativeBase(index, vec2(limit, 0)).x
  nodes.measureChildren(index, limit, base, distributes)

  if distributes:
    var items: seq[Item]

    for child in nodes.flowChildren(index):
      items.add nodes.measuredItem(child, style, base)

    if nodes[index].text.len > 0:
      items.add nodes[index].textItem

    discard items.distribute(limit, style.gap, style.mainOverflow == fit)
    nodes.remeasureWrapped(items, limit)

  nodes[index].measured = nodes.hugged(index)


proc arrange(nodes: var seq[Node]; index: int; position, size: Vec2)


proc overlapSpan(
  align: Align;
  explicit: Length;
  measured, available, marginStart, marginEnd: float32
): (float32, float32) =
  let room = max(available - marginStart - marginEnd, 0)
  var length = explicit.pixelsOr(measured)

  if not explicit.isFixed and align in {inherit, stretch}:
    length = room

  let offset =
    case align
    of Align.center: (room - length) / 2
    of Align.finish: room - length
    else: 0'f32

  (marginStart + offset, length)


proc settle(nodes: var seq[Node]; index: int; width: float32)


proc remeasureAnchored(nodes: var seq[Node]; child: int; room: float32) =
  if not nodes[child].wraps:
    return

  let assigned = nodes[child].style.width.isFixed
  nodes.measure(child, if assigned: nodes[child].measured.x else: room, assigned)

  if nodes[child].settles:
    nodes.settle(child, nodes[child].measured.x)


proc arrangeAnchored(nodes: var seq[Node]; child: int; position, size: Vec2) =
  let style {.cursor.} = nodes[child].style
  let anchoring = style.anchored.get
  let room = max(size - style.marginTotal, vec2(0, 0))
  nodes.remeasureAnchored(child, room.x)
  let measured = nodes[child].measured
  let origin = position + vec2(style.margin.left, style.margin.top)
  let point = origin + room * anchoring.point + anchoring.offset
  nodes.arrange(child, point - measured * anchoring.pivot, measured)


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
    if nodes[child].style.anchored.isSome:
      nodes.arrangeAnchored(child, position, size)
    else:
      nodes.arrangeOverlap(child, position, size)


proc stretchCross(node: Node; item: Item; available: float32): float32 =
  if node.scrollable and node.style.crossOverflow != fit:
    return max(available, item.cross)

  max(0'f32, available)


proc crossLength(node: Node; item: Item; available: float32): float32 =
  let room = available - item.marginCrossStart - item.marginCrossEnd
  result = item.cross

  if item.align == stretch and not item.explicitCross:
    result = node.stretchCross(item, room)

  if node.style.crossOverflow == fit:
    result = min(result, max(room, 0))

  result = result.bounded(item.minCross, item.maxCross)


proc settleWidths(nodes: var seq[Node]; index: int; width, content: float32) =
  if not nodes[index].relativeChildren:
    return

  let base = nodes.relativeBase(index, vec2(content, 0)).x
  let inner = max(width - nodes[index].style.border * 2, 0)

  for child in nodes.children(index):
    nodes[child].resolveWidths(if nodes[child].style.leavesFlow: inner else: base)


proc settleItem(nodes: var seq[Node]; item: Item; width: float32) =
  if item.node != noNode and nodes[item.node].settles:
    nodes.settle(item.node, width)


proc settleRow(nodes: var seq[Node]; index: int; content: float32) =
  let style {.cursor.} = nodes[index].style
  var items: seq[Item]

  if nodes[index].text.len > 0:
    items.add nodes[index].textItem

  for child in nodes.flowChildren(index):
    items.add nodes.item(child, style)

  discard items.distribute(content, style.gap, style.mainOverflow == fit)

  for item in items:
    nodes.settleItem(item, item.main)


proc settleColumn(nodes: var seq[Node]; index: int; content: float32) =
  for child in nodes.flowChildren(index):
    let item = nodes.item(child, nodes[index].style)
    nodes.settleItem(item, nodes[index].crossLength(item, content))


proc settleOverlap(nodes: var seq[Node]; child: int; width: float32) =
  if not nodes[child].settles:
    return

  let style {.cursor.} = nodes[child].style

  if style.anchored.isSome:
    nodes.settle(child, nodes[child].measured.x)
    return

  let margin = style.margin
  let span = overlapSpan(style.alignSelf, style.width, nodes[child].measured.x, width, margin.left, margin.right)
  nodes.settle(child, span[1])


proc settleHeights(nodes: var seq[Node]; index: int) =
  let style {.cursor.} = nodes[index].style

  if not nodes[index].relativeChildren or not style.height.isFixed:
    return

  let content = max(nodes[index].measured.y - style.insetTotal.y, 0)
  let base = nodes.relativeBase(index, vec2(0, content)).y

  for child in nodes.flowChildren(index):
    nodes[child].resolveRatio(base)


proc settle(nodes: var seq[Node]; index: int; width: float32) =
  let content = max(width - nodes[index].style.insetTotal.x, 0)
  nodes.settleWidths(index, width, content)
  nodes.settleHeights(index)

  if nodes[index].style.direction == row:
    nodes.settleRow(index, content)
  else:
    nodes.settleColumn(index, content)

  for child in nodes.overlapChildren(index):
    nodes.settleOverlap(child, max(width - nodes[index].style.border * 2, 0))

  if nodes[index].style.followsWidth:
    nodes[index].style.height = pixels(width / nodes[index].style.aspectRatio.get)

  nodes[index].measured.y = nodes.hugged(index).y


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
  let crossMargins = item.marginCrossStart + item.marginCrossEnd
  let itemCross = nodes[index].crossLength(item, crossAvailable)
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


proc resolveChildren(nodes: var seq[Node]; index: int; content: Vec2) =
  if not nodes[index].relativeChildren:
    return

  let base = nodes.relativeBase(index, content)
  let border = nodes[index].style.border * 2
  let inner = max(nodes[index].size - vec2(border, border), vec2(0, 0))

  for child in nodes.children(index):
    nodes[child].resolveSizes(if nodes[child].style.leavesFlow: inner else: base)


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
  nodes.resolveChildren(index, contentSize)

  var items: seq[Item]

  if nodes[index].text.len > 0:
    nodes.shapeLines(index, contentSize.x)
    items.add nodes.alignedTextItem(index, contentSize.x)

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


proc markRelative(nodes: var seq[Node]; index: int) =
  let parent = nodes[index].parent

  if nodes[index].style.hasRelativeSizes and nodes[index].kind == boxNode and parent != noNode:
    nodes[parent].relativeChildren = true


proc markRatio(nodes: var seq[Node]; index: int) =
  nodes[index].style.followHeight()

  if nodes[index].style.followsWidth:
    nodes[index].settles = true

  let parent = nodes[index].parent

  if nodes[index].settles and nodes[index].kind == boxNode and parent != noNode:
    nodes[parent].settles = true


proc markNodes(nodes: var seq[Node]) =
  for index in countdown(nodes.high, 0):
    nodes.markWrapping(index)
    nodes.markRelative(index)
    nodes.markRatio(index)


proc layout*(nodes: var seq[Node]; size: Vec2) =
  if nodes.len == 0:
    return

  nodes.markNodes()
  nodes.measure(0, size.x)

  if nodes[0].settles:
    nodes.settle(0, size.x)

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

  if nodes[index].settles:
    nodes.settle(index, nodes[index].measured.x)

  nodes[index].measured


proc arrangeFloating*(nodes: var seq[Node]; index: int; position, size: Vec2) =
  nodes.arrange(index, position, size)


{.pop.}

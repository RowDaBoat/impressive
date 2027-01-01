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
import ../image
import ../core {.all.}
import scrollbars {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Mouse)
privateAccess(ScrollFrame)
privateAccess(Bounds)

const
  revealMargin = 4'f32


proc visible(overflow: Overflow; overflowing: bool): bool =
  case overflow
  of scroll: overflowing
  of scrollAlways: true
  else: false


proc scrolled(offset: Vec2; style: ComputedStyle): Vec2 =
  let horizontal = if style.horizontalOverflow.scrolls: offset.x else: 0
  let vertical = if style.verticalOverflow.scrolls: offset.y else: 0
  vec2(horizontal, vertical)


proc overflowStyle(style: ComputedStyle): seq[Property] =
  @[
    horizontalOverflow(style.horizontalOverflow),
    verticalOverflow(style.verticalOverflow)
  ]


proc scrollsAny(style: ComputedStyle): bool =
  style.horizontalOverflow.scrolls or style.verticalOverflow.scrolls


proc wheel(ui: Ui; root: Handle; viewport: Id): Vec2 =
  if ui.nodes[root.node].style.disabled:
    return vec2(0, 0)

  ui.wheelDelta(viewport)


proc clampOffset(offset, content, view: Vec2): Vec2 =
  vec2(clamp(offset.x, 0, max(content.x - view.x, 0)), clamp(offset.y, 0, max(content.y - view.y, 0)))


proc revealAxis(offset, low, high, view: float32): float32 =
  if low - revealMargin < 0:
    return offset + low - revealMargin

  if high + revealMargin > view:
    return offset + min(high + revealMargin - view, low - revealMargin)

  offset


proc revealed(ui: Ui; viewport: Id; offset: Vec2): Vec2 =
  if not ui.revealReady or viewport notin ui.chain(ui.revealId):
    return offset

  let view = ui.previousBounds[viewport]
  let target = ui.previousBounds[ui.revealId]
  let low = target.position - view.position
  let high = low + target.size
  vec2(revealAxis(offset.x, low.x, high.x, view.size.x), revealAxis(offset.y, low.y, high.y, view.size.y))


proc openScrollFrame(
  ui: var Ui;
  id: Id;
  offset: var Vec2;
  class: openArray[Class];
  style: openArray[Property];
  focused: bool
): ScrollFrame =
  result.root = ui.openBox(id, "", withClass(scrollBoxClass, class), style, false, focused = focused)
  let rootStyle = ui.nodes[result.root.node].style
  let body = hash((result.root.id, hash("body")))
  let viewport = hash((body, hash("viewport")))
  let previous = ui.previousBounds.getOrDefault(viewport)
  result.content = previous.content
  result.view = previous.size
  result.offset = offset
  let moved = ui.revealed(viewport, offset) - ui.wheel(result.root, viewport)
  offset = clampOffset(moved, result.content, result.view).scrolled(rootStyle)

  if viewport in ui.previousBounds:
    result.shift = offset - previous.scroll

  ui.scrollShift += result.shift
  result.horizontalBar = rootStyle.horizontalOverflow.visible(result.content.x > result.view.x)
  result.verticalBar = rootStyle.verticalOverflow.visible(result.content.y > result.view.y)
  result.body = ui.boxAt(hash("body"), "", [widgetBodyClass], [])
  result.viewport = ui.boxAt(hash("viewport"), "", [widgetViewportClass], rootStyle.overflowStyle)
  ui.nodes[result.viewport.node].scrollable = true
  ui.nodes[result.root.node].scrollPort = result.viewport.id


proc openScrollBox*(
  ui: var Ui;
  site: Id;
  offset: var Vec2;
  class: openArray[Class];
  style: openArray[Property]
): ScrollFrame =
  ui.openScrollFrame(ui.scopedId(site), offset, class, style, false)


proc barWidth(ui: Ui; bar: Handle): float32 =
  let width = ui.nodes[bar.node].style.width

  if width == auto:
    return ui.previousBounds.getOrDefault(bar.id).size.x

  width.pixelsOr(0)


proc scrollCorner(ui: var Ui; bar: Handle) =
  if bar.node == 0:
    return

  let corner = ui.boxAt(hash("corner"), "", [widgetCornerClass], [width(ui.barWidth(bar))])
  ui.defaultCursor(corner.node, arrowCursor)
  ui.closeBox(corner)


proc bottomBar(ui: var Ui; frame: ScrollFrame; offset: var float32; bar: Handle) =
  let spacing = ui.nodes[frame.body.node].style.gap
  let row = ui.boxAt(hash("bottom"), "", [scrollBarRowClass], [direction(Direction.row), gap(spacing)])
  let horizontalBar = ui.scrollbarAt(hash("horizontal"), offset, frame.content.x, frame.view.x, horizontal, [], [
    grow(1)
  ])
  ui.linkScrollBar(horizontalBar, frame.viewport.id, horizontal)
  ui.scrollCorner(bar)
  ui.defaultCursor(row.node, arrowCursor)
  ui.closeBox(row)


proc closeScrollBox*(ui: var Ui; frame: ScrollFrame; offset: var Vec2): Handle {.discardable.} =
  let rootStyle = ui.nodes[frame.root.node].style
  var moved = clampOffset(offset, frame.content, frame.view).scrolled(rootStyle)
  var bar: Handle
  ui.closeBox(frame.viewport)
  ui.scrollShift -= frame.shift

  if frame.verticalBar:
    bar = ui.scrollbarAt(hash("vertical"), moved.y, frame.content.y, frame.view.y, vertical, [], [])
    ui.linkScrollBar(bar, frame.viewport.id, vertical)

  ui.closeBox(frame.body)

  if frame.horizontalBar:
    ui.bottomBar(frame, moved.x, bar)

  ui.nodes[frame.viewport.node].scroll = moved
  offset = moved
  result = ui.closeBox(frame.root)
  result.changed = moved != frame.offset


template scrollBox*(
  ui: var Ui;
  offset: var Vec2;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let frame = ui.openScrollBox(id, offset, class, style)
  body
  ui.closeScrollBox(frame, offset)


template scrollBox*(ui: var Ui; offset: var Vec2; body: untyped): Handle =
  ui.scrollBox(offset, [], [], body)


template scrollBox*(ui: var Ui; offset: var Vec2; class: openArray[Class]; body: untyped): Handle =
  ui.scrollBox(offset, class, [], body)


{.pop.}

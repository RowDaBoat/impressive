{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/macros
import std/sets
import std/tables
import std/importutils
import chroma
import ../style
import ../text
import ../image
import ../core {.all.}
import common {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Bounds)


proc thumbLength(track, minimum, content, viewport: float32): float32 =
  if content <= viewport:
    return track

  clamp(track * viewport / content, min(minimum, track), track)


proc partNode(ui: var Ui; site: string; class: Class; orientation: Orientation): int =
  let part = ui.boxAt(hash(site), "", [class], [mainSize(orientation, auto)])
  ui.closeBox(part)
  part.node


proc scrollParts(ui: var Ui; bar: Handle; offset, content, viewport: float32; orientation: Orientation) =
  let axis = if orientation == horizontal: 0 else: 1
  let measured = ui.previousBounds.getOrDefault(bar.id).size[axis]
  let track = if measured > 0: measured else: 1
  let before = ui.partNode("before", widgetRestClass, orientation)
  let knob = ui.partNode("knob", widgetThumbClass, orientation)
  let after = ui.partNode("after", widgetRestClass, orientation)
  let minimum = if measured > 0: ui.nodes[knob].style.minSize else: 0
  let thumb = thumbLength(track, minimum, content, viewport)
  let range = max(content - viewport, 0)
  let rest = track - thumb
  let leading = if range > 0: rest * offset / range else: 0
  ui.nodes[before].style.grow = leading
  ui.nodes[knob].style.grow = thumb
  ui.nodes[after].style.grow = max(rest - leading, 0)


proc barWheel(ui: Ui; bar: Handle; orientation: Orientation): float32 =
  if ui.nodes[bar.node].style.disabled:
    return 0

  ui.wheelDelta(bar.id)[orientation.ord]


proc thumbFraction(ui: Ui; id: Id; orientation: Orientation): float32 =
  let fraction = ui.dragFraction(id, orientation)

  if orientation == vertical:
    return 1 - fraction

  fraction


proc scrollbarAt*(
  ui: var Ui;
  site: Id;
  offset: var float32;
  content, viewport: float32;
  orientation: Orientation;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  result = ui.boxAt(
    site,
    "",
    scrollbarClass.orientedClasses(orientation, class),
    @[orientedDirection(orientation)] & @style
  )
  let range = max(content - viewport, 0)
  ui.linkScrollBar(result, result.id, orientation)
  var moved = clamp(offset - ui.barWheel(result, orientation), 0, range)
  ui.grab(result, orientation)

  if result.held and range > 0:
    moved = ui.thumbFraction(result.id, orientation) * range

  result.changed = moved != offset
  offset = moved
  ui.scrollParts(result, offset, content, viewport, orientation)
  ui.defaultCursor(result.node, arrowCursor)
  ui.closeBox(result)


template scrollbar*(
  ui: var Ui;
  offset: var float32;
  content, viewport: float32;
  orientation = vertical;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.scrollbarAt(id, offset, content, viewport, orientation, class, style)


{.pop.}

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


proc scrollParts(ui: var Ui; offset, content, viewport: float32; orientation: Orientation) =
  var before = 0'f32
  var thumb = 1'f32
  var after = 0'f32

  if content > viewport:
    before = offset / content
    thumb = viewport / content
    after = max(1 - before - thumb, 0)

  ui.part("before", widgetRestClass, [mainSize(orientation, 0), grow(before)])
  ui.part("knob", widgetThumbClass, [mainSize(orientation, 0), grow(thumb)])
  ui.part("after", widgetRestClass, [mainSize(orientation, 0), grow(after)])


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
  ui.scrollParts(offset, content, viewport, orientation)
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

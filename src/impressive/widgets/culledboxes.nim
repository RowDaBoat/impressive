{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/macros
import std/tables
import std/importutils
import vmath
import ../drawlist
import ../style
import ../layout
import ../core {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Bounds)
privateAccess(CullRecord)
privateAccess(CulledBox)
privateAccess(CulledFrame)
privateAccess(FocusStop)
privateAccess(DragDrop)


proc built*(frame: CulledFrame): bool =
  frame.built


proc outOfView(ui: Ui; id: Id): bool =
  if id notin ui.previousBounds:
    return false

  let bounds = ui.previousBounds[id]
  let extent = max(bounds.size, bounds.content)
  let box = ClipRect(position: bounds.position - ui.scrollShift, size: extent)
  bounds.clip.intersect(box).isEmpty


proc inside(ui: Ui; id, ancestor: Id): bool =
  var current = id

  while current != 0 and current in ui.previousBounds:
    if current == ancestor:
      return true

    current = ui.previousBounds[current].parent


proc remembers(record: CullRecord; id: Id): bool =
  for stop in record.stops:
    if stop.id == id and id != 0:
      return true


proc holdsPointer(ui: Ui; id: Id): bool =
  if ui.activeIds[MouseButton.left] in ui.previousScrollBars:
    return true

  for button in MouseButton:
    if ui.inside(ui.activeIds[button], id):
      return true

  ui.inside(ui.dragDrop.source, id)


proc holds(ui: Ui; id: Id; record: CullRecord): bool =
  if ui.focusPending and record.stops.len > 0:
    return true

  if record.remembers(ui.focusId) or record.remembers(ui.revealId):
    return true

  ui.inside(ui.focusId, id) or ui.inside(ui.revealId, id) or ui.holdsPointer(id)


proc dynamicAbove(ui: Ui): bool =
  for index in ui.stack:
    if ui.nodes[index].style.dynamic:
      return true


proc placeholder(ui: var Ui; box: Handle) =
  let size = ui.cullRecords[box.id].inner
  let filler = ui.boxAt(hash("culled"), "", [], [
    width size.x,
    height size.y,
    clickThrough true
  ])
  ui.closeBox(filler)


proc openCulled*(
  ui: var Ui;
  site: Id;
  class: openArray[Class];
  style: openArray[Property];
  checked = false
): CulledFrame =
  let id = ui.scopedId(site)
  result.box = ui.openBox(id, "", class, style, checked)
  result.built = true
  result.dynamic = ui.dynamicAbove

  if result.dynamic:
    ui.cullRecords.del(id)
    return

  result.firstNode = ui.nodes.len
  result.firstStop = ui.focusStops.len
  result.firstCulled = ui.culledBoxes.len
  let record = addr ui.cullRecords.mgetOrPut(id, CullRecord())
  let held = ui.holds(id, record[])
  let size = ui.previousBounds.getOrDefault(id).size
  let parentSize = ui.previousBounds.getOrDefault(ui.nodes[ui.nodes[result.box.node].parent].id).size
  let resized = size != record.size or parentSize != record.parentSize
  let settled = record.known and not record.pinned and not record.held and not held and not resized
  record.held = held
  record.size = size
  record.parentSize = parentSize
  result.built = not (settled and ui.outOfView(id))

  if result.built:
    return

  ui.placeholder(result.box)
  ui.focusStops.add record.stops
  ui.culledBoxes.add CulledBox(id: id, node: result.box.node)


proc remember(ui: var Ui; frame: CulledFrame) =
  let record = addr ui.cullRecords[frame.box.id]
  record.known = true
  record.pinned = false
  record.stops = ui.focusStops[frame.firstStop .. ^1]
  record.ids.setLen(0)

  for index in frame.firstNode ..< ui.nodes.len:
    record.ids.add ui.nodes[index].id
    record.pinned = record.pinned or ui.nodes[index].kind == floatingNode or ui.nodes[index].style.dynamic

  for index in frame.firstCulled ..< ui.culledBoxes.len:
    record.ids.add ui.cullRecords[ui.culledBoxes[index].id].ids
    record.pinned = record.pinned or ui.cullRecords[ui.culledBoxes[index].id].pinned


proc closeCulled*(ui: var Ui; frame: CulledFrame): Handle {.discardable.} =
  if frame.built and not frame.dynamic:
    ui.remember(frame)
    ui.builtBoxes.add CulledBox(id: frame.box.id, node: frame.box.node)

  ui.closeBox(frame.box)


template culledAt*(
  ui: var Ui;
  site: Id;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  let frame = ui.openCulled(site, class, style)

  if frame.built:
    body

  ui.closeCulled(frame)


template culled*(ui: var Ui; class: openArray[Class]; style: openArray[Property]; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.culledAt(id, class, style, body)


template culled*(ui: var Ui; class: openArray[Class]; body: untyped): Handle =
  ui.culled(class, [], body)


template culled*(ui: var Ui; body: untyped): Handle =
  ui.culled([], [], body)


{.pop.}

{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/macros
import std/sequtils
import std/sets
import std/tables
import std/importutils
import vmath
import ../style
import ../core {.all.}
import ../payloads

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Mouse)
privateAccess(ButtonState)
privateAccess(Bounds)
privateAccess(DragDrop)
privateAccess(DropCandidate)
privateAccess(ContentDrag)

type
  DragBox[T] = ref object of RootObj
    value: T

  Drop*[T] = object
    over*: bool
    dropped*: bool
    payload*: T
    at*: Vec2
    target: Id

const
  dragSlop = 4'f32
  dragPreviewOffset = vec2(14, 14)


proc dragging*(ui: Ui): bool =
  ui.dragDrop.source != 0


proc dragging*(ui: Ui; source: Handle): bool =
  source.id != 0 and ui.dragDrop.source == source.id


proc disabledBox(ui: Ui; handle: Handle): bool =
  handle.node > 0 and handle.node < ui.nodes.len and ui.nodes[handle.node].style.disabled


proc climbs(ui: Ui; current, id: Id): bool =
  current != id and current != 0 and current in ui.previousBounds and ui.previousFocusStops.findStop(current) < 0


proc heldInside(ui: Ui; id: Id): bool =
  var current = ui.activeIds[MouseButton.left]

  while ui.climbs(current, id):
    current = ui.previousBounds[current].parent

  id != 0 and current == id


proc startsDrag(ui: Ui; handle: Handle): bool =
  let button = ui.mouse.buttons[MouseButton.left]

  if ui.dragging or ui.dragDrop.cancelled or not button.down or ui.disabledBox(handle):
    return false

  length(ui.mouse.position - button.pressPosition) > dragSlop and ui.heldInside(handle.id)


proc holdSource(ui: var Ui; handle: Handle; payload: ref RootObj; outgoing: DragContent): bool =
  ui.dragDrop.sources.incl handle.id

  if ui.dragDrop.source != handle.id and not ui.startsDrag(handle):
    return false

  if ui.dragDrop.source != handle.id:
    ui.activeIds[MouseButton.left] = 0

  ui.dragDrop.source = handle.id
  ui.dragDrop.payload = payload
  ui.dragDrop.outgoing = outgoing
  true


proc holdContent(ui: var Ui; handle: Handle; content: DragContent): bool =
  ui.holdSource(handle, ContentDrag(content: content), content)


proc dragSource*[T](ui: var Ui; handle: Handle; payload: T): bool {.discardable.} =
  when T is Files | Url | Text:
    ui.holdContent(handle, payload.toContent)
  else:
    ui.holdSource(handle, DragBox[T](value: payload), DragContent())


proc payload(ui: Ui): ref RootObj =
  ui.dragDrop.payload


proc content(payload: ref RootObj): DragContent =
  if payload of ContentDrag:
    return ContentDrag(payload).content


proc carries[T](payload: ref RootObj): bool {.nimcall.} =
  if payload.isNil:
    return false

  payload of DragBox[T] or payload.content.offers(T)


proc value[T](payload: ref RootObj; kind: typedesc[T]): T =
  if payload of DragBox[T]:
    return DragBox[T](payload).value

  payload.content.fromContent(T)


proc fractionIn(ui: Ui; id: Id): Vec2 =
  let bounds = ui.previousBounds.getOrDefault(id)

  if bounds.size.x <= 0 or bounds.size.y <= 0:
    return vec2(0.5, 0.5)

  (ui.mouse.position - bounds.position) / bounds.size


proc holdTarget(ui: var Ui; handle: Handle; accepts: proc (payload: ref RootObj): bool {.nimcall.}): bool =
  if ui.disabledBox(handle):
    return false

  ui.dragDrop.candidates.add DropCandidate(id: handle.id, accepts: accepts)
  ui.dragDrop.target == handle.id and accepts(ui.dragDrop.payload)


proc released(ui: Ui): bool =
  ui.dragDrop.released


proc dropTarget*[T](ui: var Ui; handle: Handle; kind: typedesc[T]): Drop[T] =
  if not ui.holdTarget(handle, carries[T]):
    return

  Drop[T](
    over: true,
    dropped: ui.released,
    payload: ui.payload.value(T),
    at: ui.fractionIn(handle.id),
    target: handle.id
  )


proc axis(orientation: Orientation): int =
  if orientation == horizontal: 0 else: 1


proc before*[T](drop: Drop[T]; orientation = vertical): bool =
  drop.at[orientation.axis] < 0.5


proc insertion*[T](drop: Drop[T]; index: int; orientation = vertical): int =
  if drop.before(orientation): index else: index + 1


proc markerLength(size: Vec2; orientation: Orientation): Property =
  if orientation == horizontal:
    return height(size.y)

  width(size.x)


proc showMarker(ui: var Ui; target: Id; before: bool; orientation: Orientation) =
  let size = ui.previousBounds.getOrDefault(target).size
  var fraction = vec2(0.5, 0.5)
  fraction[orientation.axis] = if before: 0'f32 else: 1'f32
  let site = hash((target, hash("dropMarker")))
  let place = placement(Handle(id: target).anchor(fraction), vec2(0.5, 0.5), pinned = true)
  let marker = ui.layerAt(site, place, [dropMarkerClass], [markerLength(size, orientation)])
  ui.closeBox(marker)


proc dropMarker*[T](ui: var Ui; drop: Drop[T]; orientation = vertical) =
  if drop.over:
    ui.showMarker(drop.target, drop.before(orientation), orientation)


proc openDragPreview*(
  ui: var Ui;
  site: Id;
  source: Handle;
  class: openArray[Class];
  style: openArray[Property]
): Handle =
  if not ui.dragging(source):
    return

  let placement = at(ui.mouse.position + dragPreviewOffset)
  ui.layerAt(site, placement, withClass(dragPreviewClass, class), style)


proc closeDragPreview*(ui: var Ui; preview: Handle): Handle {.discardable.} =
  if preview.node <= 0:
    return preview

  for index in preview.node ..< ui.nodes.len:
    ui.nodes[index].style.clickThrough = true

  ui.closeBox(preview)


template dragPreview*(
  ui: var Ui;
  source: Handle;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let preview = ui.openDragPreview(id, source, class, style)

  if ui.dragging(source):
    body

  ui.closeDragPreview(preview)


template dragPreview*(ui: var Ui; source: Handle; body: untyped): Handle =
  ui.dragPreview(source, [], [], body)


template dragPreview*(ui: var Ui; source: Handle; class: openArray[Class]; body: untyped): Handle =
  ui.dragPreview(source, class, [], body)


proc moveTo*[T](list: var seq[T]; moved: openArray[T]; index: int) =
  var slot = index
  var kept: seq[T]

  for position, item in list:
    if item notin moved:
      kept.add item
    elif position < index:
      dec slot

  kept.insert(moved, clamp(slot, 0, kept.len))
  list = kept


{.pop.}

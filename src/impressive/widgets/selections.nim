{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/sets
import std/tables
import std/importutils
import vmath
import ../style
import ../core {.all.}
import scrollboxes {.all.}
import textediting {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Mouse)
privateAccess(ButtonState)
privateAccess(Bounds)
privateAccess(DragDrop)
privateAccess(ScrollFrame)

type
  Selection*[T] = object
    multiple*: bool
    items: seq[T]
    rows: seq[T]
    building: seq[T]
    before: seq[T]
    list: Id
    dragging: bool
    dragMoved: bool
    dragAnchor: T
    dragBase: seq[T]
    hasActivated: bool
    activatedItem: T
    pending: bool
    pendingItem: T
    virtual: bool
    chosen: seq[T]
    revealing: bool
    revealIndex: int

  LongFrame* = object
    list: ScrollFrame
    inner: Handle
    count: int
    rowHeight: float32
    rows*: Slice[int]

  KeyMove = object
    target: int
    extend: bool


proc select*[T](selection: var Selection[T]; item: T) =
  selection.items = @[item]


proc select*[T](selection: var Selection[T]; items: openArray[T]) =
  selection.items.setLen(0)

  for item in items:
    if item notin selection.items:
      selection.items.add item


proc deselect*[T](selection: var Selection[T]; item: T) =
  let index = selection.items.find(item)

  if index >= 0:
    selection.items.delete(index)


proc selectAdditive*[T](selection: var Selection[T]; item: T) =
  if item in selection.items:
    selection.deselect(item)
  else:
    selection.items.add item


proc selectAdditive*[T](selection: var Selection[T]; items: openArray[T]) =
  for item in items:
    if item notin selection.items:
      selection.items.add item


proc clear*[T](selection: var Selection[T]) =
  selection.items.setLen(0)


proc selection*[T](selection: Selection[T]): seq[T] =
  selection.items


proc isSelected*[T](selection: Selection[T]; item: T): bool =
  item in selection.items


proc lastSelection*[T](selection: Selection[T]): T =
  if selection.items.len > 0:
    return selection.items[^1]


proc dragged*[T](selection: Selection[T]; item: T): seq[T] =
  if not selection.isSelected(item):
    return @[item]

  for row in selection.rows:
    if selection.isSelected(row):
      result.add row

  for selected in selection.items:
    if selected notin result:
      result.add selected


proc report(handle: var Handle; changed, activated: bool) =
  handle.changed = changed
  handle.activated = activated


proc pressClicks(ui: Ui): int =
  ui.mouse.buttons[MouseButton.left].clicks


proc pressModifiers(ui: Ui): set[Modifier] =
  ui.mouse.buttons[MouseButton.left].pressModifiers


proc leftDown(ui: Ui): bool =
  ui.mouse.buttons[MouseButton.left].down


proc keyEvents(ui: Ui): seq[Event] =
  ui.keyboard


proc rowId[T](list: Id; item: T): Id =
  hash((list, hash(item)))


proc moveLast[T](selection: var Selection[T]; item: T) =
  selection.deselect(item)
  selection.items.add item


proc span[T](rows: seq[T]; first, last: int): seq[T] =
  let step = if last >= first: 1 else: -1
  var index = first

  while index != last + step:
    result.add rows[index]
    index += step


proc addRange[T](selection: var Selection[T]; first, last: int) =
  let items = selection.rows.span(first, last)
  selection.selectAdditive(items)
  selection.moveLast(selection.rows[last])


proc dropRange[T](selection: var Selection[T]; first, last: int) =
  let step = if last >= first: 1 else: -1

  for item in selection.rows.span(first, last - step):
    selection.deselect(item)

  selection.moveLast(selection.rows[last])


proc rangeFromLast[T](selection: var Selection[T]; last: int) =
  let first = selection.rows.find(selection.lastSelection)

  if selection.items.len == 0 or first < 0:
    selection.select(selection.rows[last])
    return

  selection.addRange(first, last)


proc activate[T](selection: var Selection[T]; item: T) =
  selection.hasActivated = true
  selection.activatedItem = item


proc pressedControl(ui: Ui; row: Id): bool =
  var current = ui.pressIds[MouseButton.left]

  while current != row and current != 0 and current in ui.previousBounds:
    if ui.previousFocusStops.findStop(current) >= 0:
      return true

    current = ui.previousBounds[current].parent


proc pressedRow(ui: Ui; row: Id): bool =
  let press = ui.mouse.buttons[MouseButton.left]
  press.pressed and row in ui.pressChains[MouseButton.left] and not ui.pressedControl(row)


proc rowIndex[T](ui: Ui; selection: Selection[T]; matches: proc (ui: Ui; row: Id): bool): int =
  result = -1

  for index, item in selection.rows:
    if result < 0 and matches(ui, rowId(selection.list, item)):
      result = index


proc hoveredRow(ui: Ui; row: Id): bool =
  row in ui.hoverChain


proc focusedRow(ui: Ui; row: Id): bool =
  row == ui.focusId


proc startDrag[T](selection: var Selection[T]; item: T; base: seq[T]) =
  selection.dragging = true
  selection.dragMoved = false
  selection.dragAnchor = item
  selection.dragBase = base


proc pressAdditive[T](selection: var Selection[T]; item: T) =
  let base = selection.items
  selection.selectAdditive(item)
  selection.startDrag(item, base)


proc applyPress[T](selection: var Selection[T]; index: int; modifiers: set[Modifier]) =
  let item = selection.rows[index]

  if selection.multiple and modifiers.isShortcut:
    selection.pressAdditive(item)
  elif selection.multiple and shift in modifiers:
    selection.rangeFromLast(index)
  else:
    selection.select(item)
    selection.startDrag(item, @[])


proc wasSource(ui: Ui; id: Id): bool =
  id in ui.dragDrop.previousSources


proc draggedAway(ui: Ui): bool =
  ui.dragDrop.source != 0 or ui.dragDrop.cancelled


proc draggable[T](ui: Ui; selection: Selection[T]; item: T): bool =
  ui.wasSource(rowId(selection.list, item))


proc deferPress[T](ui: Ui; selection: var Selection[T]; item: T): bool =
  let plain = not ui.pressModifiers.isShortcut and shift notin ui.pressModifiers
  result = plain and selection.isSelected(item) and ui.draggable(selection, item)

  if result:
    selection.pending = true
    selection.pendingItem = item


proc selectByPress[T](ui: Ui; selection: var Selection[T]) =
  let index = ui.rowIndex(selection, pressedRow)

  if index < 0:
    return

  if ui.pressClicks >= 2:
    selection.activate(selection.rows[index])
    return

  if ui.deferPress(selection, selection.rows[index]):
    return

  selection.applyPress(index, ui.pressModifiers)

  if ui.draggable(selection, selection.rows[index]):
    selection.dragging = false


proc settlePress[T](ui: Ui; selection: var Selection[T]) =
  if not selection.pending or ui.leftDown:
    return

  selection.pending = false

  if not ui.draggedAway:
    selection.select(selection.pendingItem)


proc dragTo[T](selection: var Selection[T]; index: int) =
  let anchor = selection.rows.find(selection.dragAnchor)

  if anchor < 0:
    return

  if not selection.multiple:
    selection.select(selection.rows[index])
    return

  selection.items = selection.dragBase
  selection.addRange(anchor, index)


proc selectByDrag[T](ui: Ui; selection: var Selection[T]) =
  if not ui.leftDown:
    selection.dragging = false
    return

  let index = ui.rowIndex(selection, hoveredRow)

  if index < 0:
    return

  selection.dragMoved = selection.dragMoved or selection.rows[index] != selection.dragAnchor

  if selection.dragMoved:
    selection.dragTo(index)


proc pageRows(ui: Ui; list, row: Id): int =
  let body = hash((list, hash("body")))
  let viewport = hash((body, hash("viewport")))
  let view = ui.previousBounds.getOrDefault(viewport).size.y
  let height = ui.previousBounds.getOrDefault(row).size.y

  if height <= 0:
    return 1

  max(1, int(view / height))


proc moveTarget(key: Key; current, count, page: int): int =
  case key
  of upKey: max(current - 1, 0)
  of downKey: min(current + 1, count - 1)
  of pageUpKey: max(current - page, 0)
  of pageDownKey: min(current + page, count - 1)
  of homeKey: 0
  of endKey: count - 1
  else: -1


proc focusRow(ui: var Ui; row: Id) =
  ui.takeFocus(row)
  ui.revealId = row
  ui.focusVisible = true


proc moveSelection[T](selection: var Selection[T]; current: int; move: KeyMove) =
  let item = selection.rows[move.target]

  if not move.extend:
    selection.select(item)
  elif selection.isSelected(item) and move.target != current:
    selection.dropRange(current, move.target)
  else:
    selection.addRange(current, move.target)


proc applyMove[T](ui: var Ui; selection: var Selection[T]; current: int; move: KeyMove) =
  if move.target < 0 or move.target == current:
    return

  selection.moveSelection(current, move)
  selection.revealing = true
  selection.revealIndex = move.target
  ui.focusRow(rowId(selection.list, selection.rows[move.target]))


proc spaceKeyed[T](selection: var Selection[T]; item: T; modifiers: set[Modifier]) =
  if selection.multiple and modifiers.isShortcut:
    selection.selectAdditive(item)
  else:
    selection.select(item)


proc applyCommand[T](selection: var Selection[T]; item: T; event: Event): bool =
  result = true

  if event.key == aKey and selection.multiple and event.modifiers.isShortcut:
    selection.select(selection.rows)
  elif event.key == spaceKey:
    selection.spaceKeyed(item, event.modifiers)
  elif event.key == enterKey and event.modifiers == {}:
    selection.activate(item)
  else:
    result = false


proc applyKey[T](ui: var Ui; selection: var Selection[T]; current: int; event: Event) =
  let item = selection.rows[current]

  if event.kind != keyDown or selection.applyCommand(item, event):
    return

  if event.modifiers * {control, alt, super} != {}:
    return

  let page = ui.pageRows(selection.list, rowId(selection.list, item))
  let target = moveTarget(event.key, current, selection.rows.len, page)
  let extend = selection.multiple and shift in event.modifiers
  ui.applyMove(selection, current, KeyMove(target: target, extend: extend))


proc selectByKeys[T](ui: var Ui; selection: var Selection[T]) =
  let events = ui.keyEvents

  for event in events:
    let current = ui.rowIndex(selection, focusedRow)

    if current >= 0:
      ui.applyKey(selection, current, event)


proc beginSelection[T](ui: var Ui; selection: var Selection[T]) =
  selection.before = selection.items
  selection.hasActivated = false
  ui.settlePress(selection)
  ui.selectByPress(selection)

  if selection.dragging:
    ui.selectByDrag(selection)

  ui.selectByKeys(selection)
  selection.building.setLen(0)


proc openList*[T](
  ui: var Ui;
  site: Id;
  selection: var Selection[T];
  offset: var Vec2;
  class: openArray[Class];
  style: openArray[Property]
): ScrollFrame =
  selection.list = ui.scopedId(site)
  selection.virtual = false
  ui.beginSelection(selection)
  let classes = withClass(listClass, class)
  result = ui.openScrollFrame(selection.list, offset, classes, style, false)
  ui.openFocusGroup(hash("rows"), {}, false)


proc closeList*[T](
  ui: var Ui;
  selection: var Selection[T];
  frame: ScrollFrame;
  offset: var Vec2
): Handle {.discardable.} =
  ui.closeFocusGroup()

  if selection.virtual:
    swap(selection.rows, selection.chosen)
  else:
    swap(selection.rows, selection.building)

  result = ui.closeScrollBox(frame, offset)
  result.report(selection.items != selection.before, selection.hasActivated)


const
  longOverscan = 2


proc viewHeight(frame: ScrollFrame): float32 =
  frame.view.y


proc visibleRows(count: int; rowHeight, offset, view: float32): Slice[int] =
  let first = max(int(offset / rowHeight) - longOverscan, 0)
  let last = min(int((offset + view) / rowHeight) + longOverscan, count - 1)
  first .. last


proc revealedOffset(offset: float32; index: int; rowHeight, view: float32): float32 =
  let top = index.float32 * rowHeight
  let bottom = top + rowHeight

  if top < offset:
    return top

  if bottom > offset + view:
    return bottom - view

  offset


proc openLongList*[T](
  ui: var Ui;
  site: Id;
  selection: var Selection[T];
  offset: var Vec2;
  items: openArray[T];
  rowHeight: float32;
  class: openArray[Class];
  style: openArray[Property]
): LongFrame =
  result.list = ui.openList(site, selection, offset, class, style)
  result.count = items.len
  result.rowHeight = rowHeight
  selection.virtual = true
  selection.chosen = @items

  if selection.revealing and viewHeight(result.list) > 0:
    offset.y = revealedOffset(offset.y, selection.revealIndex, rowHeight, viewHeight(result.list))

  selection.revealing = false
  result.rows = visibleRows(items.len, rowHeight, offset.y, viewHeight(result.list))
  result.inner = ui.boxAt(hash("virtual"), "", [], [direction(Direction.column), gap(0), shrink(0)])
  let before = ui.boxAt(hash("before"), "", [], [height(result.rows.a.float32 * rowHeight), shrink(0)])
  discard ui.closeBox(before)


proc closeLongList*[T](
  ui: var Ui;
  selection: var Selection[T];
  frame: LongFrame;
  offset: var Vec2
): Handle {.discardable.} =
  let hidden = max(frame.count - 1 - frame.rows.b, 0)
  let after = ui.boxAt(hash("after"), "", [], [height(hidden.float32 * frame.rowHeight), shrink(0)])
  ui.closeBox(after)
  ui.closeBox(frame.inner)
  ui.closeList(selection, frame.list, offset)


proc openSelectable*[T](
  ui: var Ui;
  selection: var Selection[T];
  item: T;
  class: openArray[Class];
  style: openArray[Property]
): Handle =
  let id = rowId(selection.list, item)
  let selected = selection.isSelected(item)
  let classes = withClass(selectableClass, class)

  if not selection.virtual:
    selection.building.add item

  result = ui.openBox(id, "", classes, style, false, selected = selected)
  result.report(false, selection.hasActivated and selection.activatedItem == item)


proc closeSelectable*(ui: var Ui; row: Handle): Handle {.discardable.} =
  ui.closeBox(row)


proc selectableLabel*[T](
  ui: var Ui;
  selection: var Selection[T];
  item: T;
  label: string;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  let row = ui.openSelectable(selection, item, class, style)
  let caption = ui.openBox(ui.scopedId(hash("label")), label, [widgetLabelClass], [], false, selected = row.selected)
  ui.closeBox(caption)
  ui.closeSelectable(row)


template list*[T](
  ui: var Ui;
  selection: var Selection[T];
  offset: var Vec2;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let frame = ui.openList(id, selection, offset, class, style)
  body
  ui.closeList(selection, frame, offset)


template list*[T](ui: var Ui; selection: var Selection[T]; offset: var Vec2; body: untyped): Handle =
  ui.list(selection, offset, [], [], body)


template list*[T](
  ui: var Ui;
  selection: var Selection[T];
  offset: var Vec2;
  class: openArray[Class];
  body: untyped
): Handle =
  ui.list(selection, offset, class, [], body)


template selectable*[T](
  ui: var Ui;
  selection: var Selection[T];
  item: T;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  let row = ui.openSelectable(selection, item, class, style)
  body
  ui.closeSelectable(row)


template selectable*[T](ui: var Ui; selection: var Selection[T]; item: T; body: untyped): Handle =
  ui.selectable(selection, item, [], [], body)


template selectable*[T](
  ui: var Ui;
  selection: var Selection[T];
  item: T;
  class: openArray[Class];
  body: untyped
): Handle =
  ui.selectable(selection, item, class, [], body)


proc selectable*[T](ui: var Ui; selection: var Selection[T]; item: T; label: string): Handle {.discardable.} =
  ui.selectableLabel(selection, item, label, [], [])


template longList*[T](
  ui: var Ui;
  selection: var Selection[T];
  offset: var Vec2;
  items: openArray[T];
  rowHeight: float32;
  class: openArray[Class];
  style: openArray[Property];
  row: untyped;
  body: untyped
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let frame = ui.openLongList(id, selection, offset, items, rowHeight, class, style)

  for row in frame.rows:
    body

  ui.closeLongList(selection, frame, offset)


template longList*[T](
  ui: var Ui;
  selection: var Selection[T];
  offset: var Vec2;
  items: openArray[T];
  rowHeight: float32;
  row: untyped;
  body: untyped
): Handle =
  ui.longList(selection, offset, items, rowHeight, [], [], row, body)


{.pop.}

{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/macros
import std/sets
import std/strutils
import std/tables
import std/importutils
import vmath
import ../style
import ../layout
import ../core {.all.}
import common {.all.}
import scrollboxes

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Bounds)
privateAccess(DropdownFrame)


proc openDropdown(
  ui: var Ui;
  site: Id;
  list: var DropdownState;
  selected: pointer;
  kind, label: string;
  class: openArray[Class];
  style: openArray[Property]
): bool =
  let id = ui.scopedId(site)
  let classes = withClass(dropdownClass, class)

  if ui.clickedAt(id, classes, style, list.open):
    list.open = not list.open

  if not list.open and ui.pressedOn(id, downKey):
    list.open = true

  var frame = DropdownFrame(open: list.open, kind: kind, selected: selected, state: addr list)
  frame.root = ui.openBox(id, "", classes, style, list.open)
  let caption = ui.boxAt(hash("label"), label, [textClass, dropdownLabelClass], [], list.open)
  ui.closeBox(caption)
  ui.part("arrow", dropdownArrowClass, [])
  ui.closeBox(frame.root)

  if frame.open:
    let width = ui.previousBounds.getOrDefault(id).size.x
    let listId = hash((id, hash("list")))
    frame.list = ui.layerAt(listId, below(frame.root), [dropdownListClass], [minWidth(width)])
    ui.openFocusGroup(listId, {vertical}, false)
    frame.scroll = ui.openScrollBox(hash("scroll"), list.scroll, [], [])

  ui.dropdownFrames.add frame
  frame.open


proc closeDropdown(ui: var Ui; list: var DropdownState): Handle {.discardable.} =
  let frame = ui.dropdownFrames.pop()
  result = frame.root
  result.changed = frame.picked

  if not frame.open:
    return

  ui.closeScrollBox(frame.scroll, list.scroll)
  ui.closeFocusGroup()
  let overlay = ui.closeBox(frame.list)

  if overlay.dismissed or ui.takeEscape:
    list.open = false


proc baseKind(kind: string): string =
  if kind.startsWith("range ") and kind.endsWith(")"):
    return kind[kind.rfind('(') + 1 ..< kind.high]

  kind


proc optionTarget(ui: var Ui; kind: string): pointer =
  doAssert ui.dropdownFrames.len > 0, "option outside of a dropdown"
  let frame = ui.dropdownFrames[^1]
  doAssert frame.kind.baseKind == kind.baseKind, "option of type " & kind & " in a dropdown of " & frame.kind
  frame.selected


proc pickOption(ui: var Ui) =
  ui.dropdownFrames[^1].state.open = false
  ui.dropdownFrames[^1].picked = true


proc openOption(ui: var Ui; id: Id; label: string; checked: bool): Handle =
  result = ui.openBox(id, "", [dropdownOptionClass], [], checked)
  let caption = ui.boxAt(hash("label"), label, [textClass, dropdownLabelClass], [], checked)
  ui.closeBox(caption)


proc optionAt*[T](ui: var Ui; value: T; label: string): Handle =
  let selected = cast[ptr T](ui.optionTarget($T))
  let id = ui.scopedId(hash(label))

  if ui.clickedAt(id, [dropdownOptionClass], [], selected[] == value):
    selected[] = value
    ui.pickOption()

  ui.openOption(id, label, selected[] == value)


template option*[T](ui: var Ui; value: T; label: string) =
  let handle = ui.optionAt(value, label)
  ui.closeBox(handle)


template option*[T](ui: var Ui; value: T; label: string; body: untyped) =
  let handle = ui.optionAt(value, label)
  body
  ui.closeBox(handle)


template dropdownAt*[T](
  ui: var Ui;
  site: Id;
  selected: var T;
  list: var DropdownState;
  label: string;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  if ui.openDropdown(site, list, addr selected, $T, label, class, style):
    body

  ui.closeDropdown(list)


template dropdown*[T](
  ui: var Ui;
  selected: var T;
  list: var DropdownState;
  label: string;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.dropdownAt(id, selected, list, label, class, style, body)


template dropdown*[T](ui: var Ui; selected: var T; list: var DropdownState; label: string; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.dropdownAt(id, selected, list, label, [], [], body)


template dropdown*[T](
  ui: var Ui;
  selected: var T;
  list: var DropdownState;
  label: string;
  class: openArray[Class];
  body: untyped
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.dropdownAt(id, selected, list, label, class, [], body)


template dropdown*[T: enum](
  ui: var Ui;
  selected: var T;
  list: var DropdownState;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.dropdownAt(id, selected, list, $selected, class, style):
    for value in T:
      ui.option(value, $value)


{.pop.}

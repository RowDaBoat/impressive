{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/tables
import std/importutils
import vmath
import ../style
import ../core {.all.}

privateAccess(Ui)
privateAccess(Mouse)
privateAccess(Bounds)


proc fraction(value, min, max: float32): float32 =
  if max <= min:
    return 0

  clamp((value - min) / (max - min), 0, 1)


proc snap(value, min, max, step: float32): float32 =
  if step <= 0:
    return value

  clamp(min + round((value - min) / step) * step, min, max)


proc dragFraction(ui: Ui; id: Id; orientation: Orientation): float32 =
  let bounds = ui.previousBounds.getOrDefault(id)
  let knob = ui.previousBounds.getOrDefault(hash((id, hash("knob"))))
  let axis = if orientation == horizontal: 0 else: 1
  let span = bounds.size[axis] - knob.size[axis]

  if span <= 0:
    return 0

  let offset = clamp((ui.mouse.position[axis] - bounds.position[axis] - ui.grabOffset) / span, 0, 1)

  if orientation == vertical:
    return 1 - offset

  offset


proc grabbed(ui: Ui; id: Id; orientation: Orientation): float32 =
  let knob = ui.previousBounds.getOrDefault(hash((id, hash("knob"))))
  let axis = if orientation == horizontal: 0 else: 1
  let offset = ui.mouse.position[axis] - knob.position[axis]

  if offset < 0 or offset > knob.size[axis]:
    return knob.size[axis] / 2

  offset


proc grab(ui: var Ui; handle: Handle; orientation: Orientation) =
  if handle.mouseDown:
    ui.grabOffset = ui.grabbed(handle.id, orientation)


proc mainSize(orientation: Orientation; length: float32): Property =
  if orientation == horizontal:
    return width(length)

  height(length)


proc part(ui: var Ui; site: string; class: Class; properties: openArray[Property]) =
  let part = ui.boxAt(hash(site), "", [class], properties)
  ui.closeBox(part)


proc space(ui: var Ui; site: string; properties: openArray[Property]) =
  let space = ui.boxAt(hash(site), "", [], @properties & @[clickThrough true])
  ui.closeBox(space)


proc orientedClasses(root: Class; orientation: Orientation; class: openArray[Class]): seq[Class] =
  result = withClass(root, class)

  if orientation == vertical:
    result.add widgetVerticalClass


proc orientedDirection(orientation: Orientation): Property =
  if orientation == horizontal:
    return direction(Direction.row)

  direction(Direction.column)


proc toggleLabel(ui: var Ui; label: string; checked: bool) =
  if label.len == 0:
    return

  let part = ui.boxAt(hash("label"), label, [widgetLabelClass], [], checked)
  ui.closeBox(part)


proc keyPressed(ui: Ui; key: Key): bool =
  for event in ui.keyboard:
    if event.kind == keyDown and event.key == key and event.modifiers * {control, alt, super} == {}:
      return true


proc pressedOn(ui: Ui; id: Id; key: Key): bool =
  ui.focusId == id and ui.keyPressed(key)


{.pop.}

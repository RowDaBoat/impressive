{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/macros
import std/sets
import std/tables
import std/importutils
import vmath
import ../style
import ../layout
import ../core {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Mouse)
privateAccess(ButtonState)


proc shown(popup: Handle): bool =
  popup.node > 0


proc openPopup*(
  ui: var Ui;
  site: Id;
  open: bool;
  placement: Placement;
  class: openArray[Class];
  style: openArray[Property]
): Handle =
  if not open:
    return

  ui.layerAt(site, placement, withClass(popupClass, class), style)


proc closePopup*(ui: var Ui; popup: Handle; open: var bool): Handle {.discardable.} =
  if not popup.shown:
    return

  result = ui.closeBox(popup)

  if result.dismissed(MouseButton.left) or result.dismissed(MouseButton.right) or ui.takeEscape:
    open = false


proc contextPlacement(ui: var Ui; area: Handle; open: var bool): Placement =
  if area.clicked(MouseButton.right):
    open = true

  at(ui.mouse.buttons[MouseButton.right].pressPosition)


template popup*(
  ui: var Ui;
  open: var bool;
  placement: Placement;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let popupHandle = ui.openPopup(id, open, placement, class, style)

  if popupHandle.shown:
    body

  ui.closePopup(popupHandle, open)


template popup*(ui: var Ui; open: var bool; placement: Placement; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let popupHandle = ui.openPopup(id, open, placement, [], [])

  if popupHandle.shown:
    body

  ui.closePopup(popupHandle, open)


template popup*(ui: var Ui; open: var bool; placement: Placement; class: openArray[Class]; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let popupHandle = ui.openPopup(id, open, placement, class, [])

  if popupHandle.shown:
    body

  ui.closePopup(popupHandle, open)


template contextMenu*(ui: var Ui; area: Handle; open: var bool; class: openArray[Class]; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let placement = ui.contextPlacement(area, open)
  let popupHandle = ui.openPopup(id, open, placement, class, [])

  if popupHandle.shown:
    body

  ui.closePopup(popupHandle, open)


template contextMenu*(ui: var Ui; area: Handle; open: var bool; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let placement = ui.contextPlacement(area, open)
  let popupHandle = ui.openPopup(id, open, placement, [], [])

  if popupHandle.shown:
    body

  ui.closePopup(popupHandle, open)


{.pop.}

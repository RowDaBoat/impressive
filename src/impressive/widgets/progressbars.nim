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

privateAccess(Handle)


proc progressParts(ui: var Ui; amount: float32; orientation: Orientation) =
  let fill = [mainSize(orientation, auto), grow(amount)]
  let rest = [mainSize(orientation, auto), grow(1 - amount)]

  if orientation == horizontal:
    ui.part("fill", widgetFillClass, fill)
    ui.part("rest", widgetRestClass, rest)
    return

  ui.part("rest", widgetRestClass, rest)
  ui.part("fill", widgetFillClass, fill)


proc progressLabel(ui: var Ui; label: string) =
  if label.len == 0:
    return

  let part = ui.boxAt(hash("label"), label, [widgetLabelClass], [])
  ui.closeBox(part)


proc openProgress(
  ui: var Ui;
  site: Id;
  orientation: Orientation;
  class: openArray[Class];
  style: openArray[Property]
): Handle =
  ui.boxAt(site, "", progressClass.orientedClasses(orientation, class), @[orientedDirection(orientation)] & @style)


proc closeProgress(ui: var Ui; handle: Handle; amount: float32; label: string; orientation: Orientation) =
  ui.progressParts(amount, orientation)
  ui.progressLabel(label)
  ui.closeBox(handle)


proc progressAt*(
  ui: var Ui;
  site: Id;
  value, min, max: float32;
  label: string;
  orientation: Orientation;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  result = ui.openProgress(site, orientation, class, style)
  ui.closeProgress(result, fraction(value, min, max), label, orientation)


proc progressAt*(
  ui: var Ui;
  site: Id;
  value: var float32;
  min, max: float32;
  interactive: bool;
  label: string;
  orientation: Orientation;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  result = ui.openProgress(site, orientation, class, style)
  ui.grab(result, orientation)

  if interactive and result.held:
    let dragged = min + ui.dragFraction(result.id, orientation) * (max - min)
    result.changed = dragged != value
    value = dragged

  ui.closeProgress(result, fraction(value, min, max), label, orientation)


template progress*(
  ui: var Ui;
  value, min, max: float32;
  label = "";
  orientation = horizontal;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.progressAt(id, value, min, max, label, orientation, class, style)


template progress*(
  ui: var Ui;
  value: var float32;
  min, max: float32;
  interactive: bool;
  label = "";
  orientation = horizontal;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.progressAt(id, value, min, max, interactive, label, orientation, class, style)


{.pop.}

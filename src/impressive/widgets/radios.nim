{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/importutils
import std/macros
import std/sets
import std/tables
import std/unicode
import vmath
import chroma
import ../style
import ../text
import ../theme
import ../image
import ../core {.all.}
import common {.all.}

privateAccess(Handle)


proc radioDot(ui: var Ui; checked: bool) =
  if not checked:
    return

  let dot = ui.boxAt(hash("mark"), "", [widgetMarkClass, widgetDotClass], [], checked)
  ui.closeBox(dot)


proc markChanged(handle: var Handle; changed: bool) =
  handle.changed = changed


proc radioAt*[T](
  ui: var Ui;
  site: Id;
  selected: var T;
  option: T;
  label: string;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  let id = ui.scopedId(site)
  let classes = withClass(radioClass, class)
  let clicked = ui.clickedAt(id, classes, style, selected == option) and selected != option

  if clicked:
    selected = option

  result = ui.openBox(id, "", classes, style, selected == option)
  result.markChanged(clicked)

  let checked = selected == option
  let box = ui.boxAt(hash("box"), "", [widgetBoxClass], [], checked)
  ui.radioDot(checked)
  ui.closeBox(box)
  ui.toggleLabel(label, checked)
  ui.closeBox(result)


template radioGroup*(ui: var Ui; key: typed; body: untyped) =
  ui.focusGroup(key, {horizontal, vertical}, true, body)


template radio*[T](
  ui: var Ui;
  selected: var T;
  option: T;
  label = "";
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.radioAt(id, selected, option, label, class, style)


{.pop.}

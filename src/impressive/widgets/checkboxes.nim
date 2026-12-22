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


proc checkMark(ui: var Ui; checked: bool) =
  if not checked:
    return

  let mark = ui.boxAt(hash("mark"), "", [widgetMarkClass, widgetCheckClass], [], checked)
  ui.closeBox(mark)


proc checkboxAt*(
  ui: var Ui;
  site: Id;
  value: var bool;
  label: string;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  let id = ui.scopedId(site)
  let classes = withClass(checkboxClass, class)
  let clicked = ui.clickedAt(id, classes, style, value)

  if clicked:
    value = not value

  result = ui.openBox(id, "", classes, style, value)
  result.changed = clicked

  let box = ui.boxAt(hash("box"), "", [widgetBoxClass], [], value)
  ui.checkMark(value)
  ui.closeBox(box)
  ui.toggleLabel(label, value)
  ui.closeBox(result)


template checkbox*(
  ui: var Ui;
  value: var bool;
  label = "";
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.checkboxAt(id, value, label, class, style)


{.pop.}

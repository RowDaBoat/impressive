{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/macros
import std/sets
import std/tables
import std/importutils
import ../style
import ../core {.all.}
import common {.all.}

privateAccess(Ui)


proc parentOrientation(ui: Ui): Orientation =
  if ui.nodes[ui.stack[^1]].style.direction == Direction.row:
    return vertical

  horizontal


proc separatorLabel(ui: var Ui; label: string) =
  if label.len == 0:
    return

  let caption = ui.boxAt(hash("label"), label, [widgetLabelClass], [])
  ui.closeBox(caption)
  ui.part("after", separatorLineClass, [])


proc separatorAt*(
  ui: var Ui;
  site: Id;
  label: string;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  let classes = orientedClasses(separatorClass, ui.parentOrientation, class)
  result = ui.boxAt(site, "", classes, style)
  ui.part("before", separatorLineClass, [])
  ui.separatorLabel(label)
  ui.closeBox(result)


template separator*(
  ui: var Ui;
  label = "";
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.separatorAt(id, label, class, style)


{.pop.}

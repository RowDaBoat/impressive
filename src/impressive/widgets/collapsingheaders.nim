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
import culledboxes

privateAccess(Ui)
privateAccess(Handle)


proc collapsingBar(ui: var Ui; open: var bool; label: string): bool =
  let id = ui.scopedId(hash("bar"))
  result = ui.clickedAt(id, [collapsingBarClass], [], open)

  if result:
    open = not open

  let bar = ui.openBox(id, "", [collapsingBarClass], [], open)
  ui.part("mark", widgetMarkClass, [])
  let caption = ui.boxAt(hash("label"), label, [widgetLabelClass], [], open)
  ui.closeBox(caption)
  ui.closeBox(bar)


proc openCollapsingHeader*(
  ui: var Ui;
  site: Id;
  open: var bool;
  label: string;
  class: openArray[Class];
  style: openArray[Property]
): Handle =
  let id = ui.scopedId(site)
  let classes = withClass(collapsingHeaderClass, class)
  result = ui.openBox(id, "", classes, style, open)
  result.changed = ui.collapsingBar(open, label)
  result.checked = open

  if open:
    ui.culledFrames.add ui.openCulled(hash("body"), [collapsingBodyClass], [], open)


proc buildsBody*(ui: Ui; header: Handle): bool =
  header.checked and ui.culledFrames[^1].built


proc closeCollapsingHeader*(ui: var Ui; header: Handle): Handle {.discardable.} =
  if header.checked:
    ui.closeCulled(ui.culledFrames.pop())

  ui.closeBox(header)


template collapsingHeaderAt*(
  ui: var Ui;
  site: Id;
  open: var bool;
  label: string;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  let header = ui.openCollapsingHeader(site, open, label, class, style)

  if ui.buildsBody(header):
    body

  ui.closeCollapsingHeader(header)


template collapsingHeader*(
  ui: var Ui;
  open: var bool;
  label: string;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.collapsingHeaderAt(id, open, label, class, style, body)


template collapsingHeader*(ui: var Ui; open: var bool; label: string; body: untyped): Handle =
  ui.collapsingHeader(open, label, [], [], body)


template collapsingHeader*(ui: var Ui; open: var bool; label: string; class: openArray[Class]; body: untyped): Handle =
  ui.collapsingHeader(open, label, class, [], body)


{.pop.}

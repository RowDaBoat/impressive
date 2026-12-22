{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/macros
import std/sets
import std/tables
import std/importutils
import ../style
import ../layout
import ../core {.all.}

privateAccess(Ui)
privateAccess(Handle)

const
  tooltipDelay* = 0.5


proc tipVisible(ui: Ui; target: Id; delay: float64): bool =
  if target notin ui.hoverSince:
    return false

  let since = ui.hoverSince[target]

  if since == Inf:
    return false

  ui.time - since >= delay


proc openTooltip*(
  ui: var Ui;
  site: Id;
  target: Handle;
  placement: Placement;
  delay: float64;
  class: openArray[Class];
  style: openArray[Property]
): Handle =
  if not ui.tipVisible(target.id, delay):
    return

  ui.layerAt(site, placement, withClass(tooltipClass, class), style)


proc shown(tip: Handle): bool =
  tip.node > 0


proc closeTooltip*(ui: var Ui; tip: Handle): Handle {.discardable.} =
  if tip.shown:
    ui.closeBox(tip)

  tip


proc tooltipLabel(ui: var Ui; tip: Handle; label: string) =
  if not tip.shown:
    return

  let text = ui.boxAt(hash("label"), label, [textClass, tooltipLabelClass], [])
  ui.closeBox(text)


proc tooltipAt*(
  ui: var Ui;
  site: Id;
  target: Handle;
  label: string;
  placement: Placement;
  delay: float64;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  let tip = ui.openTooltip(site, target, placement, delay, class, style)
  ui.tooltipLabel(tip, label)
  ui.closeTooltip(tip)


template tooltip*(
  ui: var Ui;
  target: Handle;
  label: string;
  placement: Placement;
  delay = tooltipDelay;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.tooltipAt(id, target, label, placement, delay, class, style)


template tooltip*(
  ui: var Ui;
  target: Handle;
  label: string;
  delay = tooltipDelay;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.tooltipAt(id, target, label, below(target), delay, class, style)


template tooltip*(ui: var Ui; target: Handle; placement: Placement; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let tip = ui.openTooltip(id, target, placement, tooltipDelay, [], [])

  if tip.shown:
    body

  ui.closeTooltip(tip)


template tooltip*(ui: var Ui; target: Handle; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  let tip = ui.openTooltip(id, target, below(target), tooltipDelay, [], [])

  if tip.shown:
    body

  ui.closeTooltip(tip)


{.pop.}

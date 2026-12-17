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


proc sliderParts(ui: var Ui; amount: float32; orientation: Orientation) =
  let fill = [mainSize(orientation, 0), grow(amount)]
  let rest = [mainSize(orientation, 0), grow(1 - amount)]

  if orientation == horizontal:
    ui.part("fill", widgetFillClass, fill)
    ui.part("knob", widgetKnobClass, [])
    ui.part("rest", widgetRestClass, rest)
    return

  ui.part("rest", widgetRestClass, rest)
  ui.part("knob", widgetKnobClass, [])
  ui.part("fill", widgetFillClass, fill)


proc sliderAt*(
  ui: var Ui;
  site: Id;
  value: var float32;
  min, max, step: float32;
  orientation: Orientation;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  result = ui.boxAt(
    site,
    "",
    sliderClass.orientedClasses(orientation, class),
    @[orientedDirection(orientation)] & @style
  )
  ui.grab(result, orientation)

  if result.held:
    let dragged = snap(min + ui.dragFraction(result.id, orientation) * (max - min), min, max, step)
    result.changed = dragged != value
    value = dragged

  ui.sliderParts(fraction(value, min, max), orientation)
  ui.closeBox(result)


template slider*(
  ui: var Ui;
  value: var float32;
  min, max: float32;
  step = 0'f32;
  orientation = horizontal;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.sliderAt(id, value, min, max, step, orientation, class, style)

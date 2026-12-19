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

privateAccess(Ui)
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


proc steppedValue(key: Key; value, min, max, step: float32): float32 =
  let unit = if step > 0: step else: (max - min) / 100
  let page = (max - min) / 10

  case key
  of leftKey, downKey: value - unit
  of rightKey, upKey: value + unit
  of pageDownKey: value - page
  of pageUpKey: value + page
  of homeKey: min
  of endKey: max
  else: value


proc keyedValue(ui: var Ui; value, min, max, step: float32): float32 =
  result = value

  for event in ui.keyboard:
    if event.kind == keyDown and event.modifiers == {}:
      result = snap(clamp(steppedValue(event.key, result, min, max, step), min, max), min, max, step)


proc stepSlider(ui: var Ui; handle: var Handle; value: var float32; min, max, step: float32) =
  if ui.focusId != handle.id:
    return

  let stepped = ui.keyedValue(value, min, max, step)

  if stepped == value:
    return

  value = stepped
  handle.changed = true
  ui.focusVisible = true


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

  ui.stepSlider(result, value, min, max, step)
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

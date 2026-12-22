{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/macros
import std/tables
import std/importutils
import ../style
import ../expressions
import ../core {.all.}
import numberfields {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(NumberFormat)

const
  repeatDelay = 0.4
  repeatInterval = 0.05
  pageSteps = 10


proc repeats(ui: var Ui; button: Handle): bool =
  if button.mouseDown:
    ui.repeatAt = ui.time + repeatDelay
    return true

  if button.pressed and ui.time >= ui.repeatAt:
    ui.repeatAt = ui.time + repeatInterval
    return true


proc stepButtonId(ui: Ui; site: string): Id =
  hash((ui.scopes[^1], hash(site)))


proc peekStep(ui: var Ui; site: string; blocked: bool): bool =
  let button = ui.peekAt(ui.stepButtonId(site), [stepperButtonClass], [disabled(blocked)], false)
  ui.repeats(button)


proc stepButton(ui: var Ui; site, label: string; blocked: bool) =
  let button = ui.boxAt(hash(site), label, [stepperButtonClass], [disabled(blocked)])
  ui.closeBox(button)


proc keySteps(event: Event): int =
  if event.kind != keyDown or event.modifiers * {control, alt, super} != {}:
    return 0

  case event.key
  of upKey: 1
  of downKey: -1
  of pageUpKey: pageSteps
  of pageDownKey: -pageSteps
  else: 0


proc keySteps(ui: Ui; field: Id): int =
  if ui.focusId != field:
    return 0

  for event in ui.keyboard:
    result += event.keySteps


proc withoutSteps(events: seq[Event]): seq[Event] =
  for event in events:
    if event.keySteps == 0:
      result.add event


proc draftValue(ui: Ui; field: Id; value: float64; format: NumberFormat): float64 =
  result = value
  var parsed: float64

  if field in ui.drafts and ui.drafts[field].evaluate(parsed):
    result = parsed.settled(format)


proc applySteps(ui: var Ui; field: Id; value: var float64; steps: int; step: float64; format: NumberFormat): bool =
  if steps == 0:
    return false

  let next = (ui.draftValue(field, value, format) + steps.float64 * step).settled(format)
  result = next != value
  value = next

  if field in ui.drafts:
    let shown = value.formatted(format)
    ui.drafts[field] = shown
    ui.selectDraft(shown)


proc stepField(ui: var Ui; field: Id; value: var float64; format: NumberFormat): bool =
  let keys = ui.keyboard

  if ui.focusId == field:
    ui.keyboard = keys.withoutSteps

  result = ui.editNumber(field, value, format, [numberInputClass], []).changed
  ui.keyboard = keys


proc stepperNumber(
  ui: var Ui;
  site: Id;
  value: var float64;
  step: float64;
  format: NumberFormat;
  class: openArray[Class];
  style: openArray[Property]
): Handle =
  result = ui.boxAt(site, "", withClass(stepperClass, class), style)
  let field = hash((result.id, hash("field")))
  let atLow = value <= format.low
  let atHigh = value >= format.high
  var steps = ui.keySteps(field)

  if ui.peekStep("decrease", atLow):
    dec steps

  if ui.peekStep("increase", atHigh):
    inc steps

  var changed = ui.applySteps(field, value, steps, step, format)
  ui.stepButton("decrease", "−", atLow)
  changed = ui.stepField(field, value, format) or changed
  ui.stepButton("increase", "+", atHigh)
  ui.closeBox(result)
  result.changed = changed


proc stepperAt*(
  ui: var Ui;
  site: Id;
  value: var int;
  step, min, max: int;
  snap: bool;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  var number = value.float64
  let format = numberFormat(min.float64, max.float64, 0, step.float64, snap)
  result = ui.stepperNumber(site, number, step.float64, format, class, style)

  if result.changed:
    value = number.wholeNumber


proc stepperAt*(
  ui: var Ui;
  site: Id;
  value: var float32;
  step, min, max: float32;
  decimals: int;
  snap: bool;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  var number = value.float64
  let format = numberFormat(min, max, decimals, step, snap)
  result = ui.stepperNumber(site, number, step, format, class, style)

  if result.changed:
    value = number.float32


template stepper*(
  ui: var Ui;
  value: var int;
  step = 1;
  min = int.low;
  max = int.high;
  snap = false;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.stepperAt(id, value, step, min, max, snap, class, style)


template stepper*(
  ui: var Ui;
  value: var float32;
  step = 0.1'f32;
  min = -Inf.float32;
  max = Inf.float32;
  decimals = 2;
  snap = false;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.stepperAt(id, value, step, min, max, decimals, snap, class, style)


{.pop.}

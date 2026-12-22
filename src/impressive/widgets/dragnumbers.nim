{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/macros
import std/math
import std/tables
import std/importutils
import vmath
import ../style
import ../core {.all.}
import textediting {.all.}
import numberfields {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Mouse)
privateAccess(ButtonState)
privateAccess(Scrub)
privateAccess(NumberFormat)
privateAccess(Bounds)

type
  DragKind = enum
    scrubDrag, fillDrag

  FillOptions = object
    centered: bool
    negative: Color
    positive: Color
    clickToSet: bool

const fineScale = 0.1


proc heldOn(ui: Ui; id: Id): bool =
  ui.activeIds[MouseButton.left] == id and ui.mouse.buttons[MouseButton.left].down


proc releasedFrom(ui: Ui; id: Id): bool =
  ui.activeIds[MouseButton.left] == id and ui.mouse.buttons[MouseButton.left].released


proc scrubbed(ui: Ui; id: Id): bool =
  ui.scrub.id == id and ui.scrub.moved


proc typesInto(ui: Ui; id: Id): bool =
  if ui.focusId != id:
    return false

  id in ui.drafts or not ui.heldOn(id) and not ui.scrubbed(id)


proc setsOnPress(ui: Ui; kind: DragKind; options: FillOptions): bool =
  kind == fillDrag and options.clickToSet and ui.mouse.buttons[MouseButton.left].clicks < 2


proc startScrub(ui: var Ui; handle: Handle; value: float64; immediate: bool) =
  if handle.mouseDown:
    ui.scrub = Scrub(id: handle.id, last: ui.mouse.position.x, amount: value, moved: immediate)


proc passedThreshold(ui: var Ui): bool =
  if ui.scrub.moved:
    return true

  let press = ui.mouse.buttons[MouseButton.left].pressPosition

  if abs(ui.mouse.position.x - press.x) <= dragThreshold:
    return false

  ui.scrub.moved = true
  ui.scrub.last = ui.mouse.position.x
  true


proc finiteRange(format: NumberFormat): bool =
  let span = format.high - format.low
  span > 0 and span.classify in {fcNormal, fcSubnormal}


proc fillFraction(value: float64; format: NumberFormat): float64 =
  if not format.finiteRange:
    return 0

  clamp((value - format.low) / (format.high - format.low), 0, 1)


proc pointedAmount(ui: Ui; id: Id; format: NumberFormat): float64 =
  let bounds = ui.previousBounds.getOrDefault(id)

  if bounds.size.x <= 0 or not format.finiteRange:
    return ui.scrub.amount

  let fraction = clamp((ui.mouse.position.x - bounds.position.x) / bounds.size.x, 0, 1).float64
  format.low + fraction * (format.high - format.low)


proc movedAmount(ui: Ui; id: Id; speed: float64; format: NumberFormat; kind: DragKind): float64 =
  let fine = shift in ui.mouse.modifiers

  if kind == fillDrag and not fine:
    return ui.pointedAmount(id, format)

  let scale = if fine: fineScale else: 1
  let travel = (ui.mouse.position.x - ui.scrub.last).float64
  ui.scrub.amount + travel * speed * scale


proc scrubbedValue(ui: var Ui; id: Id; speed: float64; format: NumberFormat; kind: DragKind): float64 =
  ui.scrub.amount = clamp(ui.movedAmount(id, speed, format, kind), format.low, format.high)
  ui.scrub.last = ui.mouse.position.x
  round(ui.scrub.amount, format.decimals).settled(format)


proc scrubTo(
  ui: var Ui;
  handle: Handle;
  value: var float64;
  speed: float64;
  format: NumberFormat;
  kind: DragKind
): bool =
  if ui.scrub.id != handle.id or not handle.held or not ui.passedThreshold:
    return false

  let next = ui.scrubbedValue(handle.id, speed, format, kind)
  result = next != value
  value = next


proc endScrub(ui: var Ui; id: Id) =
  if ui.scrub.id != id or not ui.releasedFrom(id):
    return

  if ui.scrub.moved:
    ui.blur(id)

  ui.scrub = Scrub()


proc fillSpan(value: float64; format: NumberFormat; options: FillOptions): Slice[float64] =
  let fraction = value.fillFraction(format)

  if not options.centered:
    return 0'f64 .. fraction

  let origin = 0'f64.fillFraction(format)
  min(origin, fraction) .. max(origin, fraction)


proc negativeSide(value: float64; options: FillOptions): bool =
  options.centered and value < 0


proc sideClasses(value: float64; options: FillOptions): seq[Class] =
  result = @[fillBarClass]

  if value.negativeSide(options):
    result.add fillNegativeClass
  else:
    result.add fillPositiveClass


proc sideColor(value: float64; options: FillOptions): seq[Property] =
  let chosen = if value.negativeSide(options): options.negative else: options.positive

  if chosen.a > 0:
    result.add background(chosen)


proc fillBar(ui: var Ui; field: Handle; value: float64; format: NumberFormat; options: FillOptions) =
  let style = ui.nodes[field.node].style
  let inner = max(ui.previousBounds.getOrDefault(field.id).size.x - style.border * 2, 0)
  let span = value.fillSpan(format, options)
  let start = inner * span.a
  let length = inner * (span.b - span.a)

  if length < 0.5:
    return

  let corner = max(style.radius.topLeft - style.border, 0)
  let leading = if start <= corner: corner else: 0
  let trailing = if start + length >= inner - corner: corner else: 0
  let placement = @[
    margin(0, 0, 0, start),
    width length,
    radius(leading, trailing, trailing, leading)
  ]
  let bar = ui.boxAt(hash("fill"), "", value.sideClasses(options), placement & value.sideColor(options))
  ui.closeBox(bar)


proc fillLabel(ui: var Ui; field: Handle; value: float64; format: NumberFormat; options: FillOptions) =
  ui.fillBar(field, value, format, options)
  let label = ui.boxAt(hash("label"), value.formatted(format), [widgetLabelClass], [])
  ui.closeBox(label)


proc shownText(value: float64; format: NumberFormat; kind: DragKind): string =
  if kind == scrubDrag:
    return value.formatted(format)


proc scrubNumber(
  ui: var Ui;
  id: Id;
  value: var float64;
  speed: float64;
  format: NumberFormat;
  kind: DragKind;
  options: FillOptions;
  class: openArray[Class];
  style: openArray[Property]
): Handle =
  result = ui.openBox(id, value.shownText(format, kind), class, style, false)
  ui.startScrub(result, value, ui.setsOnPress(kind, options))
  result.changed = ui.scrubTo(result, value, speed, format, kind)
  ui.endScrub(id)

  if kind == fillDrag:
    ui.fillLabel(result, value, format, options)

  ui.closeBox(result)

  if result.hovered or result.held:
    ui.mouseCursor = horizontalCursor


proc dragNumber(
  ui: var Ui;
  id: Id;
  value: var float64;
  speed: float64;
  format: NumberFormat;
  class: openArray[Class];
  style: openArray[Property];
  kind = scrubDrag;
  options = FillOptions()
): Handle =
  let committed = ui.commitLeft(id, value, format)
  let classes = withClass(dragInputClass, class)

  if ui.typesInto(id):
    result = ui.editNumber(id, value, format, classes, style)
  else:
    result = ui.scrubNumber(id, value, speed, format, kind, options, classes, style)

  result.changed = result.changed or committed


proc dragFloatAt*(
  ui: var Ui;
  site: Id;
  value: var float32;
  speed, min, max: float32;
  decimals: int;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  var number = value.float64
  let format = numberFormat(min, max, decimals)
  result = ui.dragNumber(ui.scopedId(site), number, speed, format, class, style)

  if result.changed:
    value = number.float32


proc dragIntAt*(
  ui: var Ui;
  site: Id;
  value: var int;
  speed: float32;
  min, max: int;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  var number = value.float64
  let format = numberFormat(min.float64, max.float64, 0)
  result = ui.dragNumber(ui.scopedId(site), number, speed, format, class, style)

  if result.changed:
    value = number.wholeNumber


proc dragComponent(
  ui: var Ui;
  index: int;
  component: var float32;
  speed: float32;
  format: NumberFormat;
  accents: bool
): bool =
  var accent: Color
  let box = ui.openComponent(index, accents, accent)
  var number = component.float64
  let id = ui.scopedId(hash("field"))
  let field = ui.dragNumber(id, number, speed, format, [index.axisClass], ui.focusedAccent(id, accent))
  ui.closeBox(box)

  if field.changed:
    component = number.float32

  field.changed


proc dragNumbers(
  ui: var Ui;
  site: Id;
  components: var openArray[float32];
  speed: float32;
  format: NumberFormat;
  accents: bool;
  class: openArray[Class];
  style: openArray[Property]
): Handle =
  result = ui.boxAt(site, "", withClass(vectorInputClass, class), style)
  var changed = false

  for index in 0 ..< components.len:
    changed = ui.dragComponent(index, components[index], speed, format, accents) or changed

  ui.closeBox(result)
  result.changed = changed


proc dragVectorAt*[T: Vec2 | Vec3 | Vec4](
  ui: var Ui;
  site: Id;
  value: var T;
  speed, min, max: float32;
  decimals: int;
  accents: bool;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  var components = value.components
  result = ui.dragNumbers(site, components, speed, numberFormat(min, max, decimals), accents, class, style)

  if result.changed:
    value.assign(components)


proc fillSpeed(ui: Ui; id: Id; format: NumberFormat): float64 =
  if not format.finiteRange:
    return 0

  let width = ui.previousBounds.getOrDefault(id).size.x
  (format.high - format.low) / max(width, 1).float64


proc fillNumber(
  ui: var Ui;
  site: Id;
  value: var float64;
  format: NumberFormat;
  options: FillOptions;
  class: openArray[Class];
  style: openArray[Property]
): Handle =
  let id = ui.scopedId(site)
  let classes = withClass(fillInputClass, class)
  ui.dragNumber(id, value, ui.fillSpeed(id, format), format, classes, style, fillDrag, options)


proc fillFloatAt*(
  ui: var Ui;
  site: Id;
  value: var float32;
  min, max: float32;
  decimals: int;
  centered: bool;
  negativeColor, positiveColor: Color;
  clickToSet: bool;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  var number = value.float64
  let options = FillOptions(
    centered: centered,
    negative: negativeColor,
    positive: positiveColor,
    clickToSet: clickToSet
  )
  result = ui.fillNumber(site, number, numberFormat(min, max, decimals), options, class, style)

  if result.changed:
    value = number.float32


proc fillIntAt*(
  ui: var Ui;
  site: Id;
  value: var int;
  min, max: int;
  centered: bool;
  negativeColor, positiveColor: Color;
  clickToSet: bool;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  var number = value.float64
  let options = FillOptions(
    centered: centered,
    negative: negativeColor,
    positive: positiveColor,
    clickToSet: clickToSet
  )
  result = ui.fillNumber(site, number, numberFormat(min.float64, max.float64, 0), options, class, style)

  if result.changed:
    value = number.wholeNumber


template dragFloat*(
  ui: var Ui;
  value: var float32;
  speed = 0.01'f32;
  min = -Inf.float32;
  max = Inf.float32;
  decimals = 2;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.dragFloatAt(id, value, speed, min, max, decimals, class, style)


template dragInt*(
  ui: var Ui;
  value: var int;
  speed = 0.2'f32;
  min = int.low;
  max = int.high;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.dragIntAt(id, value, speed, min, max, class, style)


template dragVector*[T: Vec2 | Vec3 | Vec4](
  ui: var Ui;
  value: var T;
  speed = 0.01'f32;
  min = -Inf.float32;
  max = Inf.float32;
  decimals = 2;
  accents = true;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.dragVectorAt(id, value, speed, min, max, decimals, accents, class, style)


template fillFloat*(
  ui: var Ui;
  value: var float32;
  min, max: float32;
  decimals = 2;
  centered = false;
  negativeColor = color(0, 0, 0, 0);
  positiveColor = color(0, 0, 0, 0);
  clickToSet = false;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.fillFloatAt(id, value, min, max, decimals, centered, negativeColor, positiveColor, clickToSet, class, style)


template fillInt*(
  ui: var Ui;
  value: var int;
  min, max: int;
  centered = false;
  negativeColor = color(0, 0, 0, 0);
  positiveColor = color(0, 0, 0, 0);
  clickToSet = false;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.fillIntAt(id, value, min, max, centered, negativeColor, positiveColor, clickToSet, class, style)


{.pop.}

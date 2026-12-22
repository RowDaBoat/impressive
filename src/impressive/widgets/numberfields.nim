{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/macros
import std/math
import std/strutils
import std/tables
import std/importutils
import vmath
import ../style
import ../expressions
import ../core {.all.}
import textediting {.all.}
import textinputs {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(TextEdit)

type
  NumberFormat = object
    low: float64
    high: float64
    decimals: int
    step: float64
    snap: bool

const
  snapOriginLimit = 1e9
  axisClasses = [componentXClass, componentYClass, componentZClass, componentWClass]


proc numberFormat(low, high: float64; decimals: int; step = 0'f64; snap = false): NumberFormat =
  NumberFormat(low: low, high: high, decimals: max(decimals, 0), step: step, snap: snap)


proc formatted(value: float64; format: NumberFormat): string =
  let shown = round(value, format.decimals)
  let unsigned = if shown == 0: 0'f64 else: shown
  result = formatFloat(unsigned, ffDecimal, format.decimals)

  if result.endsWith('.'):
    result.setLen(result.len - 1)


proc snapped(value: float64; format: NumberFormat): float64 =
  if not format.snap or format.step <= 0:
    return value

  let origin = if abs(format.low) <= snapOriginLimit: format.low else: 0
  origin + round((value - origin) / format.step) * format.step


proc settled(value: float64; format: NumberFormat): float64 =
  let stepped = value.snapped(format)
  let whole = if format.decimals == 0: round(stepped) else: stepped
  clamp(whole, format.low, format.high)


proc wholeNumber(value: float64): int =
  if value >= int.high.float64:
    return int.high

  if value <= int.low.float64:
    return int.low

  int(value)


proc commitDraft(value: var float64; text: string; format: NumberFormat): bool =
  var parsed: float64

  if not text.evaluate(parsed):
    return false

  let next = parsed.settled(format)
  result = next != value
  value = next


proc commitLeft(ui: var Ui; id: Id; value: var float64; format: NumberFormat): bool =
  if id notin ui.drafts or ui.focusId == id:
    return false

  result = value.commitDraft(ui.drafts[id], format)
  ui.drafts.del id


proc selectDraft(ui: var Ui; text: string) =
  ui.textEdit.anchor = 0
  ui.textEdit.caret = text.len


proc draftOf(ui: var Ui; id: Id; value: float64; format: NumberFormat): string =
  if id in ui.drafts:
    return ui.drafts[id]

  result = value.formatted(format)

  if ui.focusId == id:
    ui.selectDraft(result)


proc invalidDraft(ui: Ui; id: Id): bool =
  var parsed: float64
  id in ui.drafts and not ui.drafts[id].evaluate(parsed)


proc draftClasses(ui: Ui; id: Id; class: openArray[Class]): seq[Class] =
  result = @class

  if ui.invalidDraft(id):
    result.add numberInvalidClass


proc keepDraft(ui: var Ui; id: Id; text: string; reverting: bool) =
  if ui.focusId == id and not reverting:
    ui.drafts[id] = text
    return

  ui.drafts.del id


proc submitDraft(ui: var Ui; id: Id; value: var float64; text: string; format: NumberFormat): bool =
  result = value.commitDraft(text, format)

  if ui.focusId != id:
    return

  let shown = value.formatted(format)
  ui.drafts[id] = shown
  ui.selectDraft(shown)


proc editNumber(
  ui: var Ui;
  id: Id;
  value: var float64;
  format: NumberFormat;
  class: openArray[Class];
  style: openArray[Property]
): Handle =
  var changed = ui.commitLeft(id, value, format)
  let reverting = ui.focusId == id and ui.escapes
  var text = ui.draftOf(id, value, format)
  result = ui.textInputWithId(id, text, "", ui.draftClasses(id, class), style)
  ui.keepDraft(id, text, reverting)

  if result.submitted:
    changed = ui.submitDraft(id, value, text, format) or changed

  result.changed = changed


proc floatInputAt*(
  ui: var Ui;
  site: Id;
  value: var float32;
  min, max: float32;
  decimals: int;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  var number = value.float64
  let format = numberFormat(min, max, decimals)
  result = ui.editNumber(ui.scopedId(site), number, format, withClass(numberInputClass, class), style)

  if result.changed:
    value = number.float32


proc intInputAt*(
  ui: var Ui;
  site: Id;
  value: var int;
  min, max: int;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  var number = value.float64
  let format = numberFormat(min.float64, max.float64, 0)
  result = ui.editNumber(ui.scopedId(site), number, format, withClass(numberInputClass, class), style)

  if result.changed:
    value = number.wholeNumber


proc componentCount(T: typedesc): int =
  sizeof(T) div sizeof(float32)


proc matrixSize(T: typedesc): int =
  when T is Mat2: 2
  elif T is Mat3: 3
  else: 4


proc axisClass(index: int): Class =
  axisClasses[index mod axisClasses.len]


proc componentAccent(ui: var Ui; index: int): Color =
  let accent = ui.boxAt(hash("accent"), "", [componentAccentClass, index.axisClass], [])
  ui.closeBox(accent)
  ui.nodes[accent.node].style.background


proc componentStyle(accents: bool): seq[Property] =
  if not accents:
    result.add padding(0)


proc openComponent(ui: var Ui; index: int; accents: bool; accent: var Color): Handle =
  result = ui.boxAt(hash(index), "", [componentClass, index.axisClass], accents.componentStyle)
  accent = color(0, 0, 0, 0)

  if accents:
    accent = ui.componentAccent(index)


proc focusedAccent(ui: Ui; field: Id; accent: Color): seq[Property] =
  if accent.a <= 0 or ui.invalidDraft(field):
    return

  result.add focus([borderColor accent])


proc componentInput(ui: var Ui; index: int; component: var float32; format: NumberFormat; accents: bool): bool =
  var accent: Color
  let box = ui.openComponent(index, accents, accent)
  var number = component.float64
  let classes = [numberInputClass, index.axisClass]
  let id = ui.scopedId(hash("field"))
  let field = ui.editNumber(id, number, format, classes, ui.focusedAccent(id, accent))
  ui.closeBox(box)

  if field.changed:
    component = number.float32

  field.changed


proc components[T](value: T): seq[float32] =
  for index in 0 ..< componentCount(T):
    result.add value[index]


proc assign[T](value: var T; components: openArray[float32]) =
  for index in 0 ..< componentCount(T):
    value[index] = components[index]


proc cells[T](value: T): seq[float32] =
  for row in 0 ..< matrixSize(T):
    for column in 0 ..< matrixSize(T):
      result.add value[column, row]


proc assignCells[T](value: var T; cells: openArray[float32]) =
  let size = matrixSize(T)

  for row in 0 ..< size:
    for column in 0 ..< size:
      value[column, row] = cells[row * size + column]


proc vectorNumbers(
  ui: var Ui;
  site: Id;
  components: var openArray[float32];
  format: NumberFormat;
  accents: bool;
  class: openArray[Class];
  style: openArray[Property]
): Handle =
  result = ui.boxAt(site, "", withClass(vectorInputClass, class), style)
  var changed = false

  for index in 0 ..< components.len:
    changed = ui.componentInput(index, components[index], format, accents) or changed

  ui.closeBox(result)
  result.changed = changed


proc matrixRow(ui: var Ui; row, size: int; cells: var openArray[float32]; format: NumberFormat; accents: bool): bool =
  let line = ui.boxAt(hash(row), "", [matrixRowClass], [])

  for column in 0 ..< size:
    result = ui.componentInput(column, cells[row * size + column], format, accents) or result

  ui.closeBox(line)


proc matrixNumbers(
  ui: var Ui;
  site: Id;
  cells: var openArray[float32];
  size: int;
  format: NumberFormat;
  accents: bool;
  class: openArray[Class];
  style: openArray[Property]
): Handle =
  result = ui.boxAt(site, "", withClass(matrixInputClass, class), style)
  var changed = false

  for row in 0 ..< size:
    changed = ui.matrixRow(row, size, cells, format, accents) or changed

  ui.closeBox(result)
  result.changed = changed


proc vectorInputAt*[T: Vec2 | Vec3 | Vec4](
  ui: var Ui;
  site: Id;
  value: var T;
  min, max: float32;
  decimals: int;
  accents: bool;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  var components = value.components
  result = ui.vectorNumbers(site, components, numberFormat(min, max, decimals), accents, class, style)

  if result.changed:
    value.assign(components)


proc matrixInputAt*[T: Mat2 | Mat3 | Mat4](
  ui: var Ui;
  site: Id;
  value: var T;
  decimals: int;
  accents: bool;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  var cells = value.cells
  let format = numberFormat(-Inf, Inf, decimals)
  result = ui.matrixNumbers(site, cells, matrixSize(T), format, accents, class, style)

  if result.changed:
    value.assignCells(cells)


template floatInput*(
  ui: var Ui;
  value: var float32;
  min = -Inf.float32;
  max = Inf.float32;
  decimals = 3;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.floatInputAt(id, value, min, max, decimals, class, style)


template intInput*(
  ui: var Ui;
  value: var int;
  min = int.low;
  max = int.high;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.intInputAt(id, value, min, max, class, style)


template vectorInput*[T: Vec2 | Vec3 | Vec4](
  ui: var Ui;
  value: var T;
  min = -Inf.float32;
  max = Inf.float32;
  decimals = 3;
  accents = true;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.vectorInputAt(id, value, min, max, decimals, accents, class, style)


template matrixInput*[T: Mat2 | Mat3 | Mat4](
  ui: var Ui;
  value: var T;
  decimals = 3;
  accents = true;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.matrixInputAt(id, value, decimals, accents, class, style)


{.pop.}

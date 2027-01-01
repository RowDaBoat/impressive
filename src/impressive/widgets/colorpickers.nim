{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/macros
import std/sets
import std/tables
import std/importutils
import vmath
import chroma
import ../style
import ../core {.all.}
import common {.all.}
import popups
import textinputs

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Bounds)
privateAccess(Mouse)

type
  ColorPickerState* = object
    open*: bool
    hue*: float32
    hex*: string


const hueStops = [
  color(1, 0, 0, 1),
  color(1, 0, 1, 1),
  color(0, 0, 1, 1),
  color(0, 1, 1, 1),
  color(0, 1, 0, 1),
  color(1, 1, 0, 1),
  color(1, 0, 0, 1)
]


proc opaque(value: Color): Color =
  color(value.r, value.g, value.b, 1)


proc clear(value: Color): Color =
  color(value.r, value.g, value.b, 0)


proc distance(a, b: Color): float32 =
  abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b)


proc syncHue(state: var ColorPickerState; value: Color) =
  let current = value.hsv

  if current.s <= 0 or current.v <= 0:
    return

  if hsv(state.hue, current.s, current.v).color.distance(value) > 0.004:
    state.hue = current.h


proc hexOf(value: Color; alpha: bool): string =
  if alpha:
    return value.toHexAlpha

  value.toHex


proc parsedHex(text: string; alpha: bool; value: var Color): bool =
  var digits = text

  if digits.len > 0 and digits[0] == '#':
    digits = digits[1 .. ^1]

  try:
    if digits.len == 6:
      let alphaValue = value.a
      value = parseHex(digits)
      value.a = alphaValue
      return true

    if digits.len == 8 and alpha:
      value = parseHexAlpha(digits)
      return true
  except CatchableError:
    discard


proc fieldFraction(ui: Ui; field, knob: Id): Vec2 =
  let bounds = ui.previousBounds.getOrDefault(field)
  let handle = ui.previousBounds.getOrDefault(knob).size
  let span = max(bounds.size - handle, vec2(1, 1))
  let offset = (ui.mouse.position - bounds.position - handle * 0.5) / span
  vec2(clamp(offset.x, 0, 1), clamp(offset.y, 0, 1))


proc spacer(ui: var Ui; site: string; amount: float32; vertical: bool) =
  let size = if vertical: height(auto) else: width(auto)
  let part = ui.boxAt(hash(site), "", [], [size, grow(amount), clickThrough(true)])
  ui.closeBox(part)


proc colorField(ui: var Ui; value: var Color; state: var ColorPickerState): bool =
  let field = ui.boxAt(hash("field"), "", [colorFieldClass], [
    background(hsv(state.hue, 100, 100).color),
    gradient(Direction.row, [color(1, 1, 1, 1), color(1, 1, 1, 0)])
  ])
  let shade = hash((field.id, hash("shade")))
  let row = hash((shade, hash("row")))
  let knob = hash((row, hash("knob")))
  var current = value.hsv

  if field.held:
    let fraction = ui.fieldFraction(field.id, knob)
    current.s = fraction.x * 100
    current.v = (1 - fraction.y) * 100
    var next = hsv(state.hue, current.s, current.v).color
    next.a = value.a
    result = next != value
    value = next

  let saturation = current.s / 100
  let brightness = current.v / 100
  let shadeBox = ui.boxAt(hash("shade"), "", [], [
    grow(1),
    direction(Direction.column),
    clickThrough(true),
    gradient(Direction.column, [color(0, 0, 0, 0), color(0, 0, 0, 1)])
  ])
  ui.spacer("above", 1 - brightness, true)
  let rowBox = ui.boxAt(hash("row"), "", [], [direction(Direction.row), clickThrough(true)])
  ui.spacer("before", saturation, false)
  let handle = ui.boxAt(hash("knob"), "", [colorHandleClass], [], field.held)
  ui.closeBox(handle)
  ui.spacer("after", 1 - saturation, false)
  ui.closeBox(rowBox)
  ui.spacer("below", brightness, true)
  ui.closeBox(shadeBox)
  ui.closeBox(field)


proc colorBar(
  ui: var Ui;
  site: string;
  amount: var float32;
  class: Class;
  style: openArray[Property];
  orientation = vertical
): bool =
  let bar = ui.boxAt(hash(site), "", [class], @[orientedDirection(orientation)] & @style)
  let across = orientation == vertical
  ui.grab(bar, orientation)

  if bar.held:
    let dragged = ui.dragFraction(bar.id, orientation)
    result = dragged != amount
    amount = dragged

  ui.spacer("rest", if across: 1 - amount else: amount, across)
  let handle = ui.boxAt(hash("knob"), "", [colorHandleClass], [], bar.held)
  ui.closeBox(handle)
  ui.spacer("fill", if across: amount else: 1 - amount, across)
  ui.closeBox(bar)


proc colorHue(ui: var Ui; value: var Color; state: var ColorPickerState): bool =
  var amount = state.hue / 360

  if not ui.colorBar("hue", amount, colorHueClass, [gradient(Direction.column, hueStops)]):
    return

  state.hue = amount * 360
  let current = value.hsv
  var next = hsv(state.hue, current.s, current.v).color
  next.a = value.a
  result = next != value
  value = next


proc colorAlpha(ui: var Ui; value: var Color): bool =
  var amount = value.a
  let fade = gradient(Direction.column, [value.opaque, value.clear])

  if not ui.colorBar("alpha", amount, colorAlphaClass, [fade]):
    return

  value.a = amount
  true


proc withChannel(value: Color; channel: int; amount: float32): Color =
  result = value

  case channel
  of 0: result.r = amount
  of 1: result.g = amount
  else: result.b = amount


proc channel(value: Color; channel: int): float32 =
  case channel
  of 0: value.r
  of 1: value.g
  else: value.b


proc colorChannel(ui: var Ui; site: string; value: var Color; channel: int): bool =
  let row = ui.boxAt(hash(site), "", [colorChannelClass], [])
  var amount = value.channel(channel)
  let low = value.opaque.withChannel(channel, 0)
  let high = value.opaque.withChannel(channel, 1)
  let fade = gradient(Direction.row, [low, high])

  if ui.colorBar("bar", amount, colorChannelBarClass, [fade], horizontal):
    value = value.withChannel(channel, amount)
    result = true

  let label = ui.boxAt(hash("value"), $int(value.channel(channel) * 255), [colorChannelValueClass], [])
  ui.closeBox(label)
  ui.closeBox(row)


proc colorHex(ui: var Ui; picker: Handle; value: var Color; state: var ColorPickerState; alpha: bool): bool =
  if ui.focusId != hash((picker.id, hash("hex"))):
    state.hex = value.hexOf(alpha)

  let field = ui.textInputAt(hash("hex"), state.hex, "", [colorHexClass], [])

  if not field.changed:
    return

  var next = value

  if state.hex.parsedHex(alpha, next) and next != value:
    value = next
    true
  else:
    false


proc colorPickerAt*(
  ui: var Ui;
  site: Id;
  value: var Color;
  state: var ColorPickerState;
  alpha: bool;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  state.syncHue(value)
  result = ui.boxAt(site, "", withClass(colorPickerClass, class), style)
  let bars = ui.boxAt(hash("bars"), "", [], [direction(Direction.row), gap(8)])
  var changed = ui.colorField(value, state)
  changed = ui.colorHue(value, state) or changed

  if alpha:
    changed = ui.colorAlpha(value) or changed

  ui.closeBox(bars)
  changed = ui.colorChannel("red", value, 0) or changed
  changed = ui.colorChannel("green", value, 1) or changed
  changed = ui.colorChannel("blue", value, 2) or changed
  changed = ui.colorHex(result, value, state, alpha) or changed
  ui.closeBox(result)
  result.changed = changed


proc colorButtonAt*(
  ui: var Ui;
  site: Id;
  value: var Color;
  state: var ColorPickerState;
  alpha: bool;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  result = ui.boxAt(site, "", withClass(colorButtonClass, class), style, state.open)

  if result.clicked:
    state.open = not state.open

  let shown = if alpha: value else: value.opaque
  let swatch = ui.boxAt(hash("swatch"), "", [colorSwatchClass], [gradient(Direction.row, [shown])])
  ui.closeBox(swatch)
  ui.closeBox(result)
  let pickerId = hash((result.id, hash("picker")))
  let popup = ui.openPopup(pickerId, state.open, below(result, vec2(0, 4)), [], [])

  if popup.node > 0:
    result.changed = ui.colorPickerAt(hash("picker"), value, state, alpha, [], []).changed

  ui.closePopup(popup, state.open)


template colorPicker*(
  ui: var Ui;
  value: var Color;
  state: var ColorPickerState;
  alpha = true;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.colorPickerAt(id, value, state, alpha, class, style)


template colorButton*(
  ui: var Ui;
  value: var Color;
  state: var ColorPickerState;
  alpha = true;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.colorButtonAt(id, value, state, alpha, class, style)


{.pop.}

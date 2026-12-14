import std/hashes
import std/tables
import std/unicode
import std/importutils
import vmath
import ../style
import ../text
import ../core {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Mouse)
privateAccess(ButtonState)
privateAccess(TextEdit)
privateAccess(Bounds)

type
  RuneClass = enum
    spaceRune, wordRune, punctuationRune

  Typing = object
    submitted: bool
    escaped: bool


proc clusterStops(text: string): seq[int] =
  var index = 0

  while index < text.len:
    result.add index
    index = text.clusterEnd(index)

  result.add text.len


proc snapped(stops: seq[int]; offset: int): int =
  for stop in stops:
    if stop > offset:
      return

    result = stop


proc previousStop(stops: seq[int]; offset: int): int =
  for stop in stops:
    if stop >= offset:
      return

    result = stop


proc nextStop(stops: seq[int]; offset: int): int =
  for stop in stops:
    if stop > offset:
      return stop

  stops[^1]


proc runeClassAt(text: string; offset: int): RuneClass =
  let rune = text.runeAt(offset)

  if rune.isWhiteSpace:
    return spaceRune

  if rune.isAlpha or rune.int32 in '0'.int32 .. '9'.int32 or rune == Rune('_'.ord):
    return wordRune

  punctuationRune


proc wordStart(text: string; stops: seq[int]; offset: int): int =
  var index = stops.find(offset)

  while index > 0 and text.runeClassAt(stops[index - 1]) == spaceRune:
    dec index

  if index == 0:
    return 0

  let kind = text.runeClassAt(stops[index - 1])

  while index > 0 and text.runeClassAt(stops[index - 1]) == kind:
    dec index

  stops[index]


proc wordEnd(text: string; stops: seq[int]; offset: int): int =
  var index = stops.find(offset)
  let last = stops.high
  let kind = if index < last: text.runeClassAt(stops[index]) else: spaceRune

  while index < last and text.runeClassAt(stops[index]) == kind:
    inc index

  while index < last and text.runeClassAt(stops[index]) == spaceRune:
    inc index

  stops[index]


proc hasSelection(edit: TextEdit): bool =
  edit.caret != edit.anchor


proc selectionStart(edit: TextEdit): int =
  min(edit.caret, edit.anchor)


proc selectionEnd(edit: TextEdit): int =
  max(edit.caret, edit.anchor)


proc moveTo(edit: var TextEdit; target: int; extend: bool) =
  edit.caret = target

  if not extend:
    edit.anchor = target


proc snap(edit: var TextEdit; text: string) =
  let stops = text.clusterStops
  edit.caret = stops.snapped(edit.caret)
  edit.anchor = stops.snapped(edit.anchor)


proc eraseSelection(text: var string; edit: var TextEdit) =
  let first = edit.selectionStart
  text = text[0 ..< first] & text[edit.selectionEnd .. ^1]
  edit.moveTo(first, false)


proc typeText(text: var string; edit: var TextEdit; piece: string) =
  text.eraseSelection(edit)
  text.insert(piece, edit.caret)
  edit.moveTo(edit.caret + piece.len, false)


proc isControl(rune: Rune): bool =
  rune.int32 < 0x20 or rune.int32 in 0x7F'i32 .. 0x9F'i32


proc typeRune(text: var string; edit: var TextEdit; rune: Rune) =
  if rune.isControl:
    return

  text.typeText(edit, rune.toUTF8)


proc eraseBack(text: var string; stops: seq[int]; edit: var TextEdit; modifiers: set[Modifier]) =
  if not edit.hasSelection:
    edit.anchor = if control in modifiers: text.wordStart(stops, edit.caret) else: stops.previousStop(edit.caret)

  text.eraseSelection(edit)


proc eraseForward(text: var string; stops: seq[int]; edit: var TextEdit; modifiers: set[Modifier]) =
  if not edit.hasSelection:
    edit.anchor = if control in modifiers: text.wordEnd(stops, edit.caret) else: stops.nextStop(edit.caret)

  text.eraseSelection(edit)


proc collapses(edit: TextEdit; modifiers: set[Modifier]): bool =
  edit.hasSelection and modifiers * {shift, control} == {}


proc stepLeft(text: string; stops: seq[int]; edit: var TextEdit; modifiers: set[Modifier]) =
  if edit.collapses(modifiers):
    edit.moveTo(edit.selectionStart, false)
    return

  let target = if control in modifiers: text.wordStart(stops, edit.caret) else: stops.previousStop(edit.caret)
  edit.moveTo(target, shift in modifiers)


proc stepRight(text: string; stops: seq[int]; edit: var TextEdit; modifiers: set[Modifier]) =
  if edit.collapses(modifiers):
    edit.moveTo(edit.selectionEnd, false)
    return

  let target = if control in modifiers: text.wordEnd(stops, edit.caret) else: stops.nextStop(edit.caret)
  edit.moveTo(target, shift in modifiers)


proc selectAll(text: string; edit: var TextEdit; modifiers: set[Modifier]) =
  if control notin modifiers:
    return

  edit.anchor = 0
  edit.caret = text.len


proc pressKey(text: var string; edit: var TextEdit; key: Key; modifiers: set[Modifier]; typing: var Typing) =
  let stops = text.clusterStops
  let extend = shift in modifiers

  case key
  of backspaceKey: text.eraseBack(stops, edit, modifiers)
  of deleteKey: text.eraseForward(stops, edit, modifiers)
  of leftKey: text.stepLeft(stops, edit, modifiers)
  of rightKey: text.stepRight(stops, edit, modifiers)
  of homeKey: edit.moveTo(0, extend)
  of endKey: edit.moveTo(text.len, extend)
  of enterKey: typing.submitted = true
  of escapeKey: typing.escaped = true
  of aKey: text.selectAll(edit, modifiers)


proc typeEvent(text: var string; edit: var TextEdit; event: Event; typing: var Typing) =
  case event.kind
  of keyDown: text.pressKey(edit, event.key, event.modifiers, typing)
  of character: text.typeRune(edit, event.rune)
  else: discard

  edit.snap(text)


proc typeInto(ui: var Ui; text: var string): Typing =
  ui.textEdit.snap(text)

  for event in ui.keyboard:
    if result.escaped:
      return

    text.typeEvent(ui.textEdit, event, result)


proc positionAt(shape: TextShape; index: int): float32 =
  if index < shape.positions.len:
    return shape.positions[index]


proc stopPositions(shape: TextShape; stops: seq[int]): seq[float32] =
  var index = 0

  for stop in stops:
    while index < shape.offsets.high and shape.offsets[index] < stop:
      inc index

    result.add shape.positionAt(index)


proc nearestStop(stops: seq[int]; positions: seq[float32]; x: float32): int =
  var closest = Inf.float32

  for index, stop in stops:
    let distance = abs(positions[index] - x)

    if distance < closest:
      closest = distance
      result = stop


proc pointedStop(ui: Ui; line: Handle; stops: seq[int]; positions: seq[float32]): int =
  let origin = ui.previousBounds.getOrDefault(line.id).position.x
  stops.nearestStop(positions, ui.mouse.position.x - origin)


proc pointCaret(ui: var Ui; field: Handle; target: int) =
  ui.textEdit.caret = target
  let extend = shift in ui.mouse.buttons[MouseButton.left].pressModifiers

  if field.mouseDown and not extend:
    ui.textEdit.anchor = target


proc selectionPart(ui: var Ui; edit: TextEdit; stops: seq[int]; positions: seq[float32]) =
  let first = positions[stops.find(edit.selectionStart)]
  let last = positions[stops.find(edit.selectionEnd)]

  if last <= first:
    return

  let part = ui.boxAt(hash("selection"), "", [widgetSelectionClass], [width(last - first)])
  ui.nodes[part.node].style.margin.left += first
  ui.closeBox(part)


proc caretPart(ui: var Ui; x: float32): float32 =
  let part = ui.boxAt(hash("caret"), "", [widgetCaretClass], [])
  ui.nodes[part.node].style.margin.left += x
  ui.closeBox(part)
  ui.nodes[part.node].style.width


proc scrolled(scroll, caret, caretWidth, content, view: float32): float32 =
  if view <= 0:
    return 0

  result = scroll

  if caret < result:
    result = caret

  if caret + caretWidth > result + view:
    result = caret + caretWidth - view

  result = clamp(result, 0, max(content + caretWidth - view, 0))


proc viewWidth(ui: Ui; field: Handle): float32 =
  let style = ui.nodes[field.node].style
  let insets = style.padding.left + style.padding.right + style.border * 2
  ui.previousBounds.getOrDefault(field.id).size.x - insets


proc editLine(ui: var Ui; field, line: Handle; text: string): float32 =
  let stops = text.clusterStops
  let positions = ui.nodes[line.node].shape.stopPositions(stops)

  if field.held:
    ui.pointCaret(field, ui.pointedStop(line, stops, positions))

  ui.selectionPart(ui.textEdit, stops, positions)
  let caret = positions[stops.find(ui.textEdit.caret)]
  let caretWidth = ui.caretPart(caret)
  ui.textEdit.scroll = scrolled(ui.textEdit.scroll, caret, caretWidth, positions[^1], ui.viewWidth(field))
  ui.textEdit.scroll


proc fitLine(ui: var Ui; line: Handle) =
  if not ui.atlas.hasFonts:
    return

  let style = ui.nodes[line.node].style
  let metrics = ui.atlas.lineMetrics(style.font, style.fontSize)
  let insets = style.padding.top + style.padding.bottom + style.border * 2
  ui.nodes[line.node].style.minHeight = max(style.minHeight, metrics.ascent - metrics.descent + insets)


proc placeLine(ui: var Ui; line: Handle; scroll: float32) =
  let style = ui.nodes[line.node].style
  let extent = ui.nodes[line.node].shape.width + style.padding.left + style.padding.right + style.border * 2
  ui.nodes[line.node].style.width = extent
  ui.nodes[line.node].style.margin.left = style.margin.left - scroll
  ui.nodes[line.node].style.margin.right = style.margin.right + scroll - extent


proc showTextCursor(ui: var Ui; field: Handle) =
  if field.hovered or field.held:
    ui.mouseCursor = textCursor


proc peekField(ui: var Ui; id: Id; classes: openArray[Class]; style: openArray[Property]): tuple[handle: Handle, disabled: bool] =
  let parent = ui.stack[^1]
  result.handle = ui.interact(id, ui.nodes[parent].style.disabled)
  result.disabled = ui.computeStyle(result.handle, classes, ui.nodes[parent].classes, style, ui.nodes[parent].states).disabled


proc focus(ui: var Ui; id: Id) =
  if ui.focusId == id:
    return

  ui.focusId = id
  ui.textEdit = TextEdit()


proc blur(ui: var Ui; id: Id) =
  if ui.focusId == id:
    ui.focusId = 0


proc claimFocus(ui: var Ui; id: Id; classes: openArray[Class]; style: openArray[Property]) =
  let peeked = ui.peekField(id, classes, style)

  if peeked.disabled:
    ui.blur(id)
    return

  if peeked.handle.mouseDown:
    ui.focus(id)


proc shownText(text, placeholder: string): string =
  if text.len == 0:
    return placeholder

  text


proc lineClasses(text, placeholder: string): seq[Class] =
  result = @[widgetTextClass]

  if text.len == 0 and placeholder.len > 0:
    result.add widgetPlaceholderClass


proc textInputAt*(ui: var Ui; site: Id; value: var string; placeholder: string; class: openArray[Class]; style: openArray[Property]): Handle {.discardable.} =
  let id = ui.scopedId(site)
  let classes = withClass(textInputClass, class)
  let original = value
  ui.claimFocus(id, classes, style)
  var typing: Typing

  if ui.focusId == id:
    typing = ui.typeInto(value)

  if typing.escaped:
    ui.blur(id)

  let focused = ui.focusId == id
  result = ui.openBox(id, "", classes, style, false, focused = focused)
  let line = ui.boxAt(hash("text"), value.shownText(placeholder), lineClasses(value, placeholder), [])
  ui.fitLine(line)
  var scroll = 0'f32

  if focused:
    scroll = ui.editLine(result, line, value)
    ui.focusSeen = true

  ui.placeLine(line, scroll)
  ui.closeBox(line)
  ui.showTextCursor(result)
  ui.closeBox(result)
  result.changed = value != original
  result.submitted = typing.submitted


template textInput*(ui: var Ui; value: var string; placeholder = ""; class: openArray[Class] = []; style: openArray[Property] = []): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.textInputAt(id, value, placeholder, class, style)

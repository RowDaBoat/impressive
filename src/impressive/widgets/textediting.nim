{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/algorithm
import std/sets
import std/hashes
import std/strutils
import std/tables
import std/unicode
import std/importutils
import vmath
import ../style
import ../layout
import ../text
import ../core {.all.}
import ../payloads
import draganddrop

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Mouse)
privateAccess(ButtonState)
privateAccess(TextEdit)
privateAccess(TextSnapshot)
privateAccess(Bounds)
privateAccess(DragDrop)
privateAccess(ContentDrag)

const
  historyLimit = 100
  dragThreshold = 4'f32
  previewWidth = 240'f32
  previewLines = 3

type
  RuneClass = enum
    spaceRune, breakRune, wordRune, punctuationRune

  Typing = object
    submitted: bool
    escaped: bool
    copied: bool
    clipboard: string

  TextLayout = object
    style: ComputedStyle
    width: float32
    page: float32
    multiline: bool

  Geometry = object
    shape: TextShape
    lines: seq[TextLine]
    textAlign: TextAlign
    available: float32
    starts: seq[int]
    stops: seq[int]

  MouseInput = object
    pressed: bool
    held: bool
    released: bool
    clicks: int
    modifiers: set[Modifier]
    point: Vec2
    travel: float32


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

  if rune == Rune('\n'.ord):
    return breakRune

  if rune.isWhiteSpace:
    return spaceRune

  if rune.isAlpha or rune.int32 in '0'.int32 .. '9'.int32 or rune == Rune('_'.ord):
    return wordRune

  punctuationRune


proc isGap(kind: RuneClass): bool =
  kind in {spaceRune, breakRune}


proc wordStart(text: string; stops: seq[int]; offset: int): int =
  var index = stops.find(offset)

  while index > 0 and text.runeClassAt(stops[index - 1]).isGap:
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

  if not kind.isGap:
    while index < last and text.runeClassAt(stops[index]) == kind:
      inc index

  while index < last and text.runeClassAt(stops[index]).isGap:
    inc index

  stops[index]


proc runAround(text: string; stops: seq[int]; offset: int): Slice[int] =
  let kind = text.runeClassAt(offset)
  var first = stops.find(offset)
  var last = first + 1

  while first > 0 and text.runeClassAt(stops[first - 1]) == kind:
    dec first

  while last < stops.high and text.runeClassAt(stops[last]) == kind:
    inc last

  stops[first] .. stops[last]


proc fallbackShape(text: string): TextShape =
  var index = 0

  while index < text.len:
    result.offsets.add index
    result.positions.add 0
    result.kinds.add(if text[index] == '\n': newline else: letter)
    result.ascents.add 0
    result.descents.add 0
    index += text.runeLenAt(index)

  result.offsets.add text.len
  result.positions.add 0


proc shapeOf(atlas: Atlas; text: string; style: ComputedStyle): TextShape =
  if not atlas.hasFonts:
    return fallbackShape(text)

  atlas.shape(style.font, text, style.fontSize, style.language)


proc geometry(atlas: Atlas; text: string; layout: TextLayout): Geometry =
  result.shape = atlas.shapeOf(text, layout.style)
  result.lines = result.shape.styledLines(layout.style, layout.width)
  result.stops = text.clusterStops
  result.textAlign = layout.style.textAlign
  result.available = if layout.width < Inf: layout.width else: 0

  for line in result.lines:
    result.starts.add result.shape.offsets[line.first]


proc lineOf(geometry: Geometry; offset: int): int =
  max(geometry.starts.upperBound(offset) - 1, 0)


proc indexOf(geometry: Geometry; offset: int): int =
  min(geometry.shape.offsets.lowerBound(offset), geometry.shape.offsets.high)


proc lineLeft(geometry: Geometry; line: int): float32 =
  geometry.textAlign.lineStart(geometry.available, geometry.lines[line].width)


proc lineOrigin(geometry: Geometry; line: int): float32 =
  geometry.shape.positions[geometry.lines[line].first] - geometry.lineLeft(line)


proc xOf(geometry: Geometry; offset: int): float32 =
  geometry.shape.positions[geometry.indexOf(offset)] - geometry.lineOrigin(geometry.lineOf(offset))


proc lineTop(geometry: Geometry; line: int): float32 =
  geometry.lines[line].top


proc lineHeight(geometry: Geometry; line: int): float32 =
  geometry.lines[line].height


proc textTop(geometry: Geometry; line: int): float32 =
  geometry.lines[line].textTop


proc textHeight(geometry: Geometry; line: int): float32 =
  geometry.lines[line].ascent - geometry.lines[line].descent


proc height(geometry: Geometry): float32 =
  geometry.shape.size(geometry.lines).height


proc lineEnd(geometry: Geometry; line: int): int =
  if line == geometry.lines.high:
    return geometry.stops[^1]

  geometry.stops.previousStop(geometry.starts[line + 1])


proc width(geometry: Geometry): float32 =
  for line in 0 .. geometry.lines.high:
    result = max(result, geometry.xOf(geometry.lineEnd(line)))


iterator ownedStops(geometry: Geometry; line: int): int =
  let last = geometry.lineEnd(line)
  var index = geometry.stops.lowerBound(geometry.starts[line])

  while index < geometry.stops.len and geometry.stops[index] <= last:
    yield geometry.stops[index]
    inc index


proc lineAt(geometry: Geometry; y: float32): int =
  for index, line in geometry.lines:
    if y < line.top + line.height:
      return index

  geometry.lines.high


proc stopAt(geometry: Geometry; line: int; x: float32): int =
  result = geometry.lineEnd(line)
  var closest = Inf.float32

  for stop in geometry.ownedStops(line):
    let distance = abs(geometry.xOf(stop) - x)

    if distance < closest:
      closest = distance
      result = stop


proc pointStop(geometry: Geometry; point: Vec2): int =
  geometry.stopAt(geometry.lineAt(point.y), point.x)


proc charAt(geometry: Geometry; text: string; point: Vec2): int =
  result = -1

  for stop in geometry.ownedStops(geometry.lineAt(point.y)):
    let character = stop < text.len and text[stop] != '\n'

    if character and (result < 0 or geometry.xOf(stop) <= point.x):
      result = stop


proc verticalTarget(geometry: Geometry; line: int; x: float32): int =
  if line < 0:
    return 0

  if line > geometry.lines.high:
    return geometry.stops[^1]

  geometry.stopAt(line, x)


proc hasSelection(edit: TextEdit): bool =
  edit.caret != edit.anchor


proc selectionStart(edit: TextEdit): int =
  min(edit.caret, edit.anchor)


proc selectionEnd(edit: TextEdit): int =
  max(edit.caret, edit.anchor)


proc selected(edit: TextEdit; text: string): string =
  text[edit.selectionStart ..< edit.selectionEnd]


proc target(edit: TextEdit): int =
  if edit.pointer == movingDrag:
    return edit.drop

  edit.caret


proc moveTo(edit: var TextEdit; target: int; extend: bool) =
  edit.caret = target

  if not extend:
    edit.anchor = target


proc snap(edit: var TextEdit; text: string) =
  let stops = text.clusterStops
  edit.caret = stops.snapped(edit.caret)
  edit.anchor = stops.snapped(edit.anchor)
  edit.drop = stops.snapped(edit.drop)


proc snapshot(edit: TextEdit; text: string): TextSnapshot =
  TextSnapshot(text: text, caret: edit.caret, anchor: edit.anchor)


proc record(edit: var TextEdit; text: string; group: EditGroup) =
  if group == noGroup or group != edit.group:
    edit.undo.add edit.snapshot(text)

  if edit.undo.len > historyLimit:
    edit.undo.delete(0)

  edit.redo.setLen(0)
  edit.group = group


proc restore(edit: var TextEdit; text: var string; snapshot: TextSnapshot) =
  text = snapshot.text
  edit.caret = snapshot.caret
  edit.anchor = snapshot.anchor
  edit.group = noGroup


proc undoEdit(text: var string; edit: var TextEdit) =
  if edit.undo.len == 0:
    return

  edit.redo.add edit.snapshot(text)
  let snapshot = edit.undo.pop()
  edit.restore(text, snapshot)


proc redoEdit(text: var string; edit: var TextEdit) =
  if edit.redo.len == 0:
    return

  edit.undo.add edit.snapshot(text)
  let snapshot = edit.redo.pop()
  edit.restore(text, snapshot)


proc forgetExternal(edit: var TextEdit; text: string) =
  if text == edit.known:
    return

  edit.undo.setLen(0)
  edit.redo.setLen(0)
  edit.group = noGroup
  edit.known = text


proc eraseRange(text: var string; edit: var TextEdit; first, last: int; group: EditGroup) =
  if first >= last:
    return

  edit.record(text, group)
  text = text[0 ..< first] & text[last .. ^1]
  edit.moveTo(first, false)


proc eraseSelection(text: var string; edit: var TextEdit) =
  text.eraseRange(edit, edit.selectionStart, edit.selectionEnd, noGroup)


proc replaceSelection(text: var string; edit: var TextEdit; piece: string; group: EditGroup) =
  edit.record(text, group)
  let first = edit.selectionStart
  text = text[0 ..< first] & piece & text[edit.selectionEnd .. ^1]
  edit.moveTo(first + piece.len, false)


proc typePiece(text: var string; edit: var TextEdit; piece: string; space: bool) =
  if edit.hasSelection or (space and not edit.typedSpace):
    edit.group = noGroup

  text.replaceSelection(edit, piece, typingGroup)
  edit.typedSpace = space


proc isControl(rune: Rune): bool =
  rune.int32 < 0x20 or rune.int32 in 0x7F'i32 .. 0x9F'i32


proc typeRune(text: var string; edit: var TextEdit; rune: Rune) =
  if rune.isControl:
    return

  text.typePiece(edit, rune.toUTF8, rune.isWhiteSpace)


proc pasted(rune: Rune; multiline: bool): string =
  if rune == Rune('\n'.ord):
    return (if multiline: "\n" else: " ")

  if rune == Rune('\t'.ord):
    return (if multiline: "    " else: " ")

  if rune.isControl:
    return ""

  rune.toUTF8


proc pasteable(text: string; multiline: bool): string =
  let unified = text.replace("\r\n", "\n").replace('\r', '\n')

  for rune in unified.runes:
    result.add rune.pasted(multiline)


const
  shortcutModifier = when defined(macosx): super else: control
  wordModifier = when defined(macosx): alt else: control


proc isShortcut(modifiers: set[Modifier]): bool =
  shortcutModifier in modifiers and alt notin modifiers


proc commandArrow(key: Key): Key =
  case key
  of leftKey, upKey: homeKey
  of rightKey, downKey: endKey
  else: key


proc withMacArrows(event: Event): Event =
  result = event
  let arrow = event.kind == keyDown and event.key in {leftKey, rightKey, upKey, downKey}

  if not defined(macosx) or not arrow or super notin event.modifiers:
    return

  result.key = event.key.commandArrow

  if event.key in {leftKey, rightKey}:
    result.modifiers.excl super


proc eraseBack(text: var string; edit: var TextEdit; modifiers: set[Modifier]) =
  if edit.hasSelection:
    text.eraseSelection(edit)
    return

  let stops = text.clusterStops

  if wordModifier in modifiers:
    text.eraseRange(edit, text.wordStart(stops, edit.caret), edit.caret, noGroup)
    return

  text.eraseRange(edit, stops.previousStop(edit.caret), edit.caret, erasingGroup)


proc eraseForward(text: var string; edit: var TextEdit; modifiers: set[Modifier]) =
  if edit.hasSelection:
    text.eraseSelection(edit)
    return

  let stops = text.clusterStops

  if wordModifier in modifiers:
    text.eraseRange(edit, edit.caret, text.wordEnd(stops, edit.caret), noGroup)
    return

  text.eraseRange(edit, edit.caret, stops.nextStop(edit.caret), erasingGroup)


proc collapses(edit: TextEdit; modifiers: set[Modifier]): bool =
  edit.hasSelection and modifiers * {shift, wordModifier} == {}


proc stepLeft(text: string; edit: var TextEdit; modifiers: set[Modifier]) =
  if edit.collapses(modifiers):
    edit.moveTo(edit.selectionStart, false)
    return

  let stops = text.clusterStops
  let target = if wordModifier in modifiers: text.wordStart(stops, edit.caret) else: stops.previousStop(edit.caret)
  edit.moveTo(target, shift in modifiers)


proc stepRight(text: string; edit: var TextEdit; modifiers: set[Modifier]) =
  if edit.collapses(modifiers):
    edit.moveTo(edit.selectionEnd, false)
    return

  let stops = text.clusterStops
  let target = if wordModifier in modifiers: text.wordEnd(stops, edit.caret) else: stops.nextStop(edit.caret)
  edit.moveTo(target, shift in modifiers)


proc keepGoal(edit: var TextEdit; geometry: Geometry) =
  if edit.hasGoal:
    return

  edit.goal = geometry.xOf(edit.caret)
  edit.hasGoal = true


proc stepLines(text: string; edit: var TextEdit; atlas: Atlas; layout: TextLayout; delta: int; extend: bool) =
  let geometry = atlas.geometry(text, layout)
  edit.keepGoal(geometry)
  let line = geometry.lineOf(edit.caret) + delta
  edit.moveTo(geometry.verticalTarget(line, edit.goal), extend)


proc stepPage(text: string; edit: var TextEdit; atlas: Atlas; layout: TextLayout; delta: int; extend: bool) =
  let geometry = atlas.geometry(text, layout)
  edit.keepGoal(geometry)
  let current = geometry.lineOf(edit.caret)
  var line = geometry.lineAt(geometry.lineTop(current) + delta.float32 * layout.page)

  if line == current:
    line += delta

  edit.moveTo(geometry.verticalTarget(line, edit.goal), extend)


proc home(text: string; edit: var TextEdit; atlas: Atlas; layout: TextLayout; modifiers: set[Modifier]) =
  if shortcutModifier in modifiers:
    edit.moveTo(0, shift in modifiers)
    return

  let geometry = atlas.geometry(text, layout)
  edit.moveTo(geometry.starts[geometry.lineOf(edit.caret)], shift in modifiers)


proc toEnd(text: string; edit: var TextEdit; atlas: Atlas; layout: TextLayout; modifiers: set[Modifier]) =
  if shortcutModifier in modifiers:
    edit.moveTo(text.len, shift in modifiers)
    return

  let geometry = atlas.geometry(text, layout)
  edit.moveTo(geometry.lineEnd(geometry.lineOf(edit.caret)), shift in modifiers)


proc enter(text: var string; edit: var TextEdit; layout: TextLayout; typing: var Typing) =
  if not layout.multiline:
    typing.submitted = true
    return

  text.typePiece(edit, "\n", true)


proc selectAll(text: string; edit: var TextEdit; modifiers: set[Modifier]) =
  if not modifiers.isShortcut:
    return

  edit.anchor = 0
  edit.caret = text.len
  edit.keepView = true


proc copy(text: string; edit: TextEdit; modifiers: set[Modifier]; typing: var Typing) =
  if not modifiers.isShortcut or not edit.hasSelection:
    return

  typing.clipboard = edit.selected(text)
  typing.copied = true


proc cut(text: var string; edit: var TextEdit; modifiers: set[Modifier]; typing: var Typing) =
  if not modifiers.isShortcut or not edit.hasSelection:
    return

  text.copy(edit, modifiers, typing)
  text.eraseSelection(edit)


proc paste(text: var string; edit: var TextEdit; modifiers: set[Modifier]; layout: TextLayout; typing: Typing) =
  if not modifiers.isShortcut:
    return

  let piece = typing.clipboard.pasteable(layout.multiline)

  if piece.len > 0:
    text.replaceSelection(edit, piece, noGroup)


proc undoKey(text: var string; edit: var TextEdit; modifiers: set[Modifier]) =
  if not modifiers.isShortcut:
    return

  if shift in modifiers:
    text.redoEdit(edit)
    return

  text.undoEdit(edit)


proc breaksGroup(key: Key; modifiers: set[Modifier]): bool =
  case key
  of leftKey, rightKey, upKey, downKey, pageUpKey, pageDownKey, homeKey, endKey, escapeKey: true
  of aKey: modifiers.isShortcut
  else: false


proc pressKey(
  text: var string;
  edit: var TextEdit;
  key: Key;
  modifiers: set[Modifier];
  atlas: Atlas;
  layout: TextLayout;
  typing: var Typing
) =
  let extend = shift in modifiers
  edit.keepView = false

  if key notin {upKey, downKey, pageUpKey, pageDownKey}:
    edit.hasGoal = false

  if key.breaksGroup(modifiers):
    edit.group = noGroup

  case key
  of backspaceKey: text.eraseBack(edit, modifiers)
  of deleteKey: text.eraseForward(edit, modifiers)
  of leftKey: text.stepLeft(edit, modifiers)
  of rightKey: text.stepRight(edit, modifiers)
  of upKey: text.stepLines(edit, atlas, layout, -1, extend)
  of downKey: text.stepLines(edit, atlas, layout, 1, extend)
  of pageUpKey: text.stepPage(edit, atlas, layout, -1, extend)
  of pageDownKey: text.stepPage(edit, atlas, layout, 1, extend)
  of homeKey: text.home(edit, atlas, layout, modifiers)
  of endKey: text.toEnd(edit, atlas, layout, modifiers)
  of enterKey: text.enter(edit, layout, typing)
  of escapeKey: typing.escaped = true
  of tabKey, spaceKey: discard
  of aKey: text.selectAll(edit, modifiers)
  of cKey: text.copy(edit, modifiers, typing)
  of xKey: text.cut(edit, modifiers, typing)
  of vKey: text.paste(edit, modifiers, layout, typing)
  of zKey: text.undoKey(edit, modifiers)


proc typeEvent(
  text: var string;
  edit: var TextEdit;
  event: Event;
  atlas: Atlas;
  layout: TextLayout;
  typing: var Typing
) =
  case event.kind
  of keyDown:
    let press = event.withMacArrows
    text.pressKey(edit, press.key, press.modifiers, atlas, layout, typing)
  of character:
    edit.hasGoal = false
    edit.keepView = false
    text.typeRune(edit, event.rune)
  else: discard

  edit.snap(text)


proc typeEvents(
  text: var string;
  edit: var TextEdit;
  events: seq[Event];
  atlas: Atlas;
  layout: TextLayout;
  typing: var Typing
) =
  for event in events:
    if typing.escaped:
      return

    text.typeEvent(edit, event, atlas, layout, typing)


proc wantsPaste(events: seq[Event]): bool =
  for event in events:
    if event.kind == keyDown and event.key == vKey and event.modifiers.isShortcut:
      return true


proc escapes(ui: Ui): bool =
  if ui.dragDrop.cancelled:
    return false

  for event in ui.keyboard:
    if event.kind == keyDown and event.key == escapeKey:
      return true


proc typeInto(ui: var Ui; text: var string; layout: TextLayout): Typing =
  var edit = move ui.textEdit

  if ui.keyboard.wantsPaste:
    result.clipboard = ui.clipboardText

  edit.forgetExternal(text)
  edit.snap(text)
  text.typeEvents(edit, ui.keyboard, ui.atlas, layout, result)
  ui.textEdit = move edit

  if result.copied:
    ui.clipboardText = result.clipboard


proc extendKey(text: string; edit: var TextEdit; key: Key; modifiers: set[Modifier]; atlas: Atlas; layout: TextLayout) =
  if shift notin modifiers:
    return

  case key
  of leftKey: text.stepLeft(edit, modifiers)
  of rightKey: text.stepRight(edit, modifiers)
  of upKey: text.stepLines(edit, atlas, layout, -1, true)
  of downKey: text.stepLines(edit, atlas, layout, 1, true)
  of pageUpKey: text.stepPage(edit, atlas, layout, -1, true)
  of pageDownKey: text.stepPage(edit, atlas, layout, 1, true)
  of homeKey: text.home(edit, atlas, layout, modifiers)
  of endKey: text.toEnd(edit, atlas, layout, modifiers)
  else: discard


proc readKey(
  text: string;
  edit: var TextEdit;
  key: Key;
  modifiers: set[Modifier];
  atlas: Atlas;
  layout: TextLayout;
  typing: var Typing
) =
  if key notin {upKey, downKey, pageUpKey, pageDownKey}:
    edit.hasGoal = false

  case key
  of aKey: text.selectAll(edit, modifiers)
  of cKey: text.copy(edit, modifiers, typing)
  else: text.extendKey(edit, key, modifiers, atlas, layout)


proc readFrom(ui: var Ui; text: string; layout: TextLayout) =
  var edit = move ui.textEdit
  var typing: Typing
  edit.snap(text)

  for event in ui.keyboard:
    if event.kind == keyDown:
      let press = event.withMacArrows
      text.readKey(edit, press.key, press.modifiers, ui.atlas, layout, typing)

  edit.snap(text)
  ui.textEdit = move edit

  if typing.copied:
    ui.clipboardText = typing.clipboard


proc mouseInput(ui: Ui; surfaces: openArray[Id]; origin: Vec2): MouseInput =
  let state = ui.mouse.buttons[MouseButton.left]
  let active = ui.activeIds[MouseButton.left] in surfaces
  result.pressed = state.pressed and ui.pressIds[MouseButton.left] in surfaces
  result.held = state.down and active
  result.released = state.released and active
  result.clicks = state.clicks
  result.modifiers = state.pressModifiers
  result.point = ui.mouse.position - origin
  result.travel = (ui.mouse.position - state.pressPosition).length


proc insideSelection(edit: TextEdit; text: string; geometry: Geometry; point: Vec2): bool =
  if not edit.hasSelection:
    return false

  let character = geometry.charAt(text, point)
  character >= edit.selectionStart and character < edit.selectionEnd


proc runAt(geometry: Geometry; text: string; point: Vec2): Slice[int] =
  let character = geometry.charAt(text, point)

  if character < 0:
    let stop = geometry.pointStop(point)
    return stop .. stop

  text.runAround(geometry.stops, character)


proc selectWord(edit: var TextEdit; text: string; geometry: Geometry; point: Vec2) =
  edit.pointer = wordPointer
  edit.word = geometry.runAt(text, point)
  edit.anchor = edit.word.a
  edit.caret = edit.word.b


proc pressPointer(edit: var TextEdit; text: string; geometry: Geometry; mouse: MouseInput) =
  edit.group = noGroup
  edit.hasGoal = false
  edit.keepView = mouse.clicks >= 3
  let stop = geometry.pointStop(mouse.point)

  if mouse.clicks >= 3:
    edit.anchor = 0
    edit.caret = text.len
    edit.pointer = allPointer
    return

  if mouse.clicks == 2:
    edit.selectWord(text, geometry, mouse.point)
    return

  if shift in mouse.modifiers:
    edit.caret = stop
    edit.pointer = charPointer
    return

  if edit.insideSelection(text, geometry, mouse.point):
    edit.pointer = pendingDrag
    edit.pressStop = stop
    return

  edit.moveTo(stop, false)
  edit.pointer = charPointer


proc extendWord(edit: var TextEdit; text: string; geometry: Geometry; point: Vec2) =
  let run = geometry.runAt(text, point)

  if run.a < edit.word.a:
    edit.anchor = edit.word.b
    edit.caret = run.a
    return

  edit.anchor = edit.word.a
  edit.caret = max(run.b, edit.word.b)


proc pastText(geometry: Geometry; point: Vec2): Vec2 =
  if point.y < 0:
    return vec2(0, point.y)

  if point.y >= geometry.height:
    return vec2(geometry.width + 1, point.y)

  point


proc startDrag(edit: var TextEdit; geometry: Geometry; mouse: MouseInput) =
  if mouse.travel <= dragThreshold:
    return

  edit.pointer = movingDrag
  edit.drop = geometry.pointStop(mouse.point)


proc dragPointer(edit: var TextEdit; text: string; geometry: Geometry; held: MouseInput) =
  var mouse = held
  mouse.point = geometry.pastText(held.point)

  case edit.pointer
  of charPointer: edit.caret = geometry.pointStop(mouse.point)
  of wordPointer: edit.extendWord(text, geometry, mouse.point)
  of pendingDrag: edit.startDrag(geometry, mouse)
  of movingDrag: edit.drop = geometry.pointStop(mouse.point)
  of noPointer, allPointer: discard


proc dropSelection(text: var string; edit: var TextEdit) =
  let first = edit.selectionStart
  let last = edit.selectionEnd

  if edit.drop >= first and edit.drop <= last:
    return

  edit.record(text, noGroup)
  let piece = text[first ..< last]
  text = text[0 ..< first] & text[last .. ^1]
  let target = if edit.drop > last: edit.drop - piece.len else: edit.drop
  text.insert(piece, target)
  edit.anchor = target
  edit.caret = target + piece.len


proc releasePointer(text: var string; edit: var TextEdit) =
  case edit.pointer
  of pendingDrag: edit.moveTo(edit.pressStop, false)
  of movingDrag: text.dropSelection(edit)
  else: discard

  edit.pointer = noPointer


proc releaseReadOnly(edit: var TextEdit) =
  if edit.pointer == pendingDrag:
    edit.moveTo(edit.pressStop, false)

  edit.pointer = noPointer


proc editState(edit: TextEdit): (int, int, int, PointerMode) =
  (edit.caret, edit.anchor, edit.drop, edit.pointer)


proc reveals(edit: TextEdit; before: (int, int, int, PointerMode); textChanged: bool): bool =
  (edit.editState != before or textChanged) and not edit.keepView


proc hovered(ui: Ui; surfaces: openArray[Id]): bool =
  var current = ui.hoverId

  while current != 0 and current notin surfaces and current in ui.previousBounds:
    current = ui.previousBounds[current].parent

  current != 0 and current in surfaces


proc showCarried(ui: var Ui; id: Id; content: string) =
  let preview = ui.openDragPreview(hash("dragPreview"), Handle(id: id), [], [])
  let line = ui.boxAt(
    hash("text"),
    content,
    [textClass],
    [maxWidth(previewWidth), maxLines(previewLines), ellipsis(true)]
  )
  ui.closeBox(line)
  ui.closeDragPreview(preview)


proc carrySelection(ui: var Ui; text: string; id: Id) =
  let content = Text(content: ui.textEdit.selected(text)).toContent
  ui.textEdit.drop = ui.textEdit.caret
  ui.dragDrop.source = id
  ui.dragDrop.payload = ContentDrag(content: content)
  ui.dragDrop.outgoing = content
  ui.showCarried(id, content.text)


proc dragSelection(ui: var Ui; text: string; surfaces: openArray[Id]; movable: bool) =
  if ui.textEdit.pointer != movingDrag:
    return

  if ui.dragDrop.cancelled:
    ui.textEdit.pointer = noPointer
  elif not movable or not ui.hovered(surfaces):
    ui.carrySelection(text, surfaces[0])
  elif ui.dragDrop.source == surfaces[0]:
    ui.endDrag()


proc pointText(
  ui: var Ui;
  text: var string;
  geometry: Geometry;
  surfaces: openArray[Id];
  textId: Id;
  pressable = true
) =
  let mouse = ui.mouseInput(surfaces, ui.previousBounds.getOrDefault(textId).position)

  if mouse.pressed and pressable:
    ui.textEdit.pressPointer(text, geometry, mouse)

  if mouse.held:
    ui.textEdit.dragPointer(text, geometry, mouse)
    ui.dragSelection(text, surfaces, true)

  if mouse.released:
    text.releasePointer(ui.textEdit)

  ui.textEdit.snap(text)


proc pointReadOnlyText(
  ui: var Ui;
  text: string;
  geometry: Geometry;
  surfaces: openArray[Id];
  origin: Vec2;
  pressable = true
) =
  let mouse = ui.mouseInput(surfaces, origin)

  if mouse.pressed and pressable:
    ui.textEdit.pressPointer(text, geometry, mouse)

  if mouse.held:
    ui.textEdit.dragPointer(text, geometry, mouse)
    ui.dragSelection(text, surfaces, false)

  if mouse.released:
    ui.textEdit.releaseReadOnly()

  ui.textEdit.snap(text)


proc peekStyle(ui: var Ui; id: Id; classes: openArray[Class]; style: openArray[Property]): ComputedStyle =
  let parent = ui.stack[^1]
  var handle = ui.interact(id, ui.nodes[parent].style.disabled)
  ui.computeChildStyle(handle, classes, style)


proc focus(ui: var Ui; id: Id) =
  if ui.focusId == id:
    return

  ui.focusId = id
  ui.textEdit = TextEdit()


proc blur(ui: var Ui; id: Id) =
  if ui.focusId == id:
    ui.focusId = 0


proc claimFocus(ui: var Ui; id: Id; disabled: bool) =
  ui.typingIds.incl id

  if disabled:
    ui.blur(id)
    return

  if ui.mouse.buttons[MouseButton.left].pressed and id in ui.pressChains[MouseButton.left]:
    ui.focus(id)


proc showTextCursor(ui: var Ui; surfaces: openArray[Id]) =
  for node in ui.stack:
    if ui.nodes[node].id in surfaces:
      ui.defaultCursor(node, textCursor)
      return


proc shownText(text, placeholder: string): string =
  if text.len == 0:
    return placeholder

  text


proc textClasses(text, placeholder: string): seq[Class] =
  result = @[widgetTextClass]

  if text.len == 0 and placeholder.len > 0:
    result.add widgetPlaceholderClass


proc textProperties(style: openArray[Property]; layout: openArray[Property]): seq[Property] =
  result = @layout

  for property in style:
    if property.kind in {PropertyKind.font, PropertyKind.fontSize, PropertyKind.language, PropertyKind.lineHeight}:
      result.add property


proc insets(style: ComputedStyle): Vec2 =
  vec2(
    style.padding.left + style.padding.right + style.border * 2,
    style.padding.top + style.padding.bottom + style.border * 2
  )


proc fitLine(ui: var Ui; line: Handle) =
  if not ui.atlas.hasFonts:
    return

  let style = ui.nodes[line.node].style
  let metrics = ui.atlas.lineMetrics(style.font, style.fontSize)
  let lineHeight = style.lineHeightOr(metrics.ascent - metrics.descent) + style.insets.y
  ui.nodes[line.node].style.minHeight = max(style.minHeight.pixelsOr(0), lineHeight).pixels


proc spaceWidth(ui: Ui; style: ComputedStyle): float32 =
  if ui.atlas.hasFonts:
    return ui.atlas.measure(style.font, " ", style.fontSize, style.language)


proc visibleEnd(geometry: Geometry; line: int; x: float32): float32 =
  let shown = geometry.lines[line]

  if shown.ellipsis:
    return min(x, geometry.lineLeft(line) + shown.width)

  x


proc selectionPart(
  ui: var Ui;
  edit: TextEdit;
  geometry: Geometry;
  line: int;
  lines: Slice[int];
  breakWidth: float32;
  origin: Vec2
) =
  let startX = if line == lines.a: geometry.xOf(edit.selectionStart) else: geometry.lineLeft(line)
  let fullEndX =
    if line == lines.b: geometry.xOf(edit.selectionEnd)
    else: geometry.xOf(geometry.lineEnd(line)) + breakWidth
  let endX = geometry.visibleEnd(line, fullEndX)

  if endX <= startX:
    return

  let part = ui.boxAt(
    hash("selection"),
    "",
    [widgetSelectionClass],
    [width(endX - startX), height(geometry.lineHeight(line))]
  )
  ui.nodes[part.node].style.margin.left += origin.x + startX
  ui.nodes[part.node].style.margin.top += origin.y + geometry.lineTop(line)
  ui.closeBox(part)


proc visibleLine(geometry: Geometry; line: int; visible: Slice[float32]): bool =
  let top = geometry.lineTop(line)
  top + geometry.lineHeight(line) >= visible.a and top <= visible.b


proc selectionParts(
  ui: var Ui;
  edit: TextEdit;
  geometry: Geometry;
  visible: Slice[float32];
  breakWidth: float32;
  origin = vec2(0, 0)
) =
  if not edit.hasSelection:
    return

  let lines = geometry.lineOf(edit.selectionStart) .. geometry.lineOf(edit.selectionEnd)

  for line in lines:
    if geometry.visibleLine(line, visible):
      ui.selectionPart(edit, geometry, line, lines, breakWidth, origin)


proc caretPart(ui: var Ui; geometry: Geometry; offset: int; caret: ComputedStyle) =
  let line = geometry.lineOf(offset)
  let extent = geometry.textHeight(line) - caret.margin.top - caret.margin.bottom

  if extent <= 0:
    return

  let part = ui.boxAt(hash("caret"), "", [widgetCaretClass], [height(extent)])
  ui.nodes[part.node].style.margin.left += geometry.xOf(offset)
  ui.nodes[part.node].style.margin.top += geometry.textTop(line)
  ui.closeBox(part)


proc editParts(ui: var Ui; geometry: Geometry; caret: ComputedStyle; visible: Slice[float32]; breakWidth: float32) =
  ui.selectionParts(ui.textEdit, geometry, visible, breakWidth)
  ui.caretPart(geometry, ui.textEdit.target, caret)


proc caretStyle(ui: var Ui; line: Handle): ComputedStyle =
  ui.peekStyle(hash((line.id, hash("caret"))), [widgetCaretClass], [])


{.pop.}

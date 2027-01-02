{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/algorithm
import std/hashes
import std/options
import std/tables
import std/importutils
import vmath
import ../style
import ../theme
import ../layout
import ../links
import ../core {.all.}
import ../payloads
import draganddrop {.all.}
import textediting {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Mouse)
privateAccess(ButtonState)
privateAccess(Bounds)
privateAccess(Geometry)
privateAccess(TextEdit)
privateAccess(DragDrop)

type
  LinkPointer = object
    hovered: int
    pressed: int

  LinkStates = object
    hovered: int
    pressed: int
    focused: int

  LinkFocus = object
    focused: int
    activated: int

  LinkReport = object
    hovered: string
    clicked: string
    cursor: Option[MouseCursor]

const noLink = -1


proc rangeAt(ranges: seq[Slice[int]]; offset: int): int =
  let index = ranges.lowerBound(offset, proc (range: Slice[int]; key: int): int = cmp(range.b, key))

  if index < ranges.len and ranges[index].a <= offset:
    return index

  noLink


proc characterEnd(geometry: Geometry; offset: int): float32 =
  let after = geometry.stops.nextStop(offset)
  geometry.shape.positions[geometry.indexOf(after)] - geometry.lineOrigin(geometry.lineOf(offset))


proc covers(geometry: Geometry; offset: int; point: Vec2): bool =
  offset >= 0 and point.x >= geometry.xOf(offset) and point.x < geometry.characterEnd(offset)


proc rangeUnder(geometry: Geometry; text: string; ranges: seq[Slice[int]]; point: Vec2): int =
  if point.y < 0 or point.y >= geometry.height:
    return noLink

  let character = geometry.charAt(text, point)

  if not geometry.covers(character, point):
    return noLink

  ranges.rangeAt(character)


proc pointerLinks(
  ui: Ui;
  surfaces: openArray[Id];
  text: string;
  ranges: seq[Slice[int]];
  layout: TextLayout;
  origin: Vec2
): LinkPointer =
  result = LinkPointer(hovered: noLink, pressed: noLink)
  let state = ui.mouse.buttons[MouseButton.left]
  let hovering = ui.hoverId in surfaces
  let active = ui.activeIds[MouseButton.left] in surfaces

  if not hovering and not active:
    return

  let geometry = ui.atlas.geometry(text, layout)

  if hovering:
    result.hovered = geometry.rangeUnder(text, ranges, ui.mouse.position - origin)

  if active:
    result.pressed = geometry.rangeUnder(text, ranges, state.pressPosition - origin)


proc linkStyle(ui: Ui; node: int; hovered, pressed, focused: bool): ComputedStyle =
  let parent {.cursor.} = ui.nodes[node]
  compute(
    ui.theme,
    [linkClass],
    parent.classes,
    [],
    hovered,
    pressed,
    parent.style.disabled,
    parent.states,
    focused = focused
  )


proc special(states: LinkStates; index: int): bool =
  index == states.hovered or index == states.pressed or index == states.focused


proc spanStyle(ui: Ui; node: int; states: LinkStates; index: int; base: ComputedStyle): ComputedStyle =
  if not states.special(index):
    return base

  ui.linkStyle(node, index == states.hovered, index == states.pressed, index == states.focused)


proc addSpans(ui: var Ui; node: int; ranges: seq[Slice[int]]; states: LinkStates; base: ComputedStyle) =
  for index, range in ranges:
    let style = ui.spanStyle(node, states, index, base)
    ui.nodes[node].spans.add TextSpan(first: range.a, last: range.b + 1, style: style)


proc linkCursor(ui: Ui; node, index: int): Option[MouseCursor] =
  some(ui.nodes[node].spans[index].style.cursor.get(pointerCursor))


proc linkId(owner: Id; range: Slice[int]): Id =
  hash((owner, hash("link"), range.a))


proc focusLink(ui: var Ui; focus: var LinkFocus; owner: Id; ranges: seq[Slice[int]]; index: int; base: ComputedStyle) =
  let id = linkId(owner, ranges[index])
  ui.registerFocus(Handle(id: id), base)

  if ui.ownsFocus(id) and ui.focusVisible:
    focus.focused = index

  if id == ui.keyActivated:
    focus.activated = index


proc focusLinks(ui: var Ui; owner: Id; ranges: seq[Slice[int]]; base: ComputedStyle): LinkFocus =
  result = LinkFocus(focused: noLink, activated: noLink)

  if not base.focusable or base.disabled:
    return

  ui.openFocusGroup(hash("links"), {horizontal, vertical}, false)

  for index in 0 .. ranges.high:
    ui.focusLink(result, owner, ranges, index, base)

  ui.closeFocusGroup()


proc dragged(ui: Ui): bool =
  let state = ui.mouse.buttons[MouseButton.left]
  (ui.mouse.position - state.pressPosition).length > multiClickSlop


proc opensLink(ui: Ui; surfaces: openArray[Id]): bool =
  let state = ui.mouse.buttons[MouseButton.left]
  state.pressed and ui.pressIds[MouseButton.left] in surfaces and state.pressModifiers.isShortcut


proc pointing(ui: Ui; hovered: int; shortcut: bool): bool =
  hovered != noLink and (not shortcut or ui.mouse.modifiers.isShortcut)


proc plainClick(label: Handle; pointer: LinkPointer; dragged: bool): int =
  if label.clicked and not dragged and pointer.pressed == pointer.hovered:
    return pointer.pressed

  noLink


proc shortcutClick(ui: Ui; label: Handle; pointer: LinkPointer): int =
  if ui.opensLink([label.id]):
    return pointer.hovered

  noLink


proc clickedRange(ui: Ui; label: Handle; pointer: LinkPointer; focus: LinkFocus; shortcut: bool): int =
  if focus.activated != noLink:
    return focus.activated

  if shortcut:
    return ui.shortcutClick(label, pointer)

  label.plainClick(pointer, ui.dragged)


proc heldRange(label: Handle; pointer: LinkPointer): int =
  if label.held and pointer.pressed == pointer.hovered:
    return pointer.pressed

  noLink


proc linkText(text: string; ranges: seq[Slice[int]]; index: int): string =
  if index != noLink:
    return text[ranges[index]]


proc labelPointer(ui: Ui; label: Handle; text: string; ranges: seq[Slice[int]]; layout: TextLayout): LinkPointer =
  if ui.nodes[label.node].style.disabled:
    return LinkPointer(hovered: noLink, pressed: noLink)

  let origin = ui.previousBounds.getOrDefault(label.id).textPosition
  ui.pointerLinks([label.id], text, ranges, layout, origin)


proc dragLink(ui: var Ui; handle: Handle; address: string) =
  let pressed = DragContent(url: address, text: address)
  let content = if ui.dragging(handle): ui.dragDrop.outgoing else: pressed

  if content.url.len > 0 and ui.holdContent(handle, content):
    ui.showCarried(handle.id, content.text)


proc linkLabel(ui: var Ui; label: var Handle; text: string; layout: TextLayout) =
  let ranges = findLinks(text)

  if ranges.len == 0:
    return

  ui.nodes[label.node].style.clickThrough = false
  let base = ui.linkStyle(label.node, false, false, false)
  let focus = ui.focusLinks(label.id, ranges, base)
  let pointer = ui.labelPointer(label, text, ranges, layout)
  let states = LinkStates(hovered: pointer.hovered, pressed: label.heldRange(pointer), focused: focus.focused)
  ui.addSpans(label.node, ranges, states, base)
  label.hoveredLink = text.linkText(ranges, pointer.hovered)
  let shortcut = ui.nodes[label.node].style.selectable
  label.clickedLink = text.linkText(ranges, ui.clickedRange(label, pointer, focus, shortcut))

  if ui.pointing(pointer.hovered, shortcut):
    ui.nodes[label.node].style.cursor = ui.linkCursor(label.node, pointer.hovered)

  if not shortcut:
    ui.dragLink(label, text.linkText(ranges, pointer.pressed))


proc pressesLink(ui: Ui; enabled: bool; text: string; geometry: Geometry; surfaces: openArray[Id]; origin: Vec2): bool =
  if not enabled or not ui.opensLink(surfaces):
    return false

  let press = ui.mouse.buttons[MouseButton.left].pressPosition - origin
  geometry.rangeUnder(text, findLinks(text), press) != noLink


proc wordClick(ui: Ui; surfaces: openArray[Id]): bool =
  let state = ui.mouse.buttons[MouseButton.left]
  let inside = ui.pressIds[MouseButton.left] in surfaces
  state.pressed and state.clicks == 2 and inside and not state.pressModifiers.isShortcut


proc selectLink(ui: var Ui; enabled: bool; text: string; geometry: Geometry; surfaces: openArray[Id]; origin: Vec2) =
  if not enabled or not ui.wordClick(surfaces):
    return

  let ranges = findLinks(text)
  let press = ui.mouse.buttons[MouseButton.left].pressPosition - origin
  let index = geometry.rangeUnder(text, ranges, press)

  if index == noLink:
    return

  ui.textEdit.word = ranges[index].a .. ranges[index].b + 1
  ui.textEdit.anchor = ui.textEdit.word.a
  ui.textEdit.caret = ui.textEdit.word.b


proc pointLinkedText(
  ui: var Ui;
  enabled: bool;
  text: var string;
  geometry: Geometry;
  surfaces: openArray[Id];
  textId: Id
) =
  let origin = ui.previousBounds.getOrDefault(textId).position
  let pressable = not ui.pressesLink(enabled, text, geometry, surfaces, origin)
  ui.pointText(text, geometry, surfaces, textId, pressable)
  ui.selectLink(enabled, text, geometry, surfaces, origin)


proc pointLinkedLabel(
  ui: var Ui;
  enabled: bool;
  text: string;
  geometry: Geometry;
  surfaces: openArray[Id];
  origin: Vec2
) =
  let pressable = not ui.pressesLink(enabled, text, geometry, surfaces, origin)
  ui.pointReadOnlyText(text, geometry, surfaces, origin, pressable)
  ui.selectLink(enabled, text, geometry, surfaces, origin)


proc editLinks(
  ui: var Ui;
  enabled: bool;
  line: Handle;
  text: string;
  layout: TextLayout;
  surfaces: openArray[Id];
  textId: Id
): LinkReport =
  let ranges = if enabled: findLinks(text) else: @[]

  if ranges.len == 0:
    return

  let base = ui.linkStyle(line.node, false, false, false)
  let origin = ui.previousBounds.getOrDefault(textId).position
  let idle = LinkPointer(hovered: noLink, pressed: noLink)
  let disabled = ui.nodes[line.node].style.disabled
  let pointer = if disabled: idle else: ui.pointerLinks(surfaces, text, ranges, layout, origin)
  ui.addSpans(line.node, ranges, LinkStates(hovered: pointer.hovered, pressed: noLink, focused: noLink), base)
  result.hovered = text.linkText(ranges, pointer.hovered)

  if ui.pointing(pointer.hovered, true):
    result.cursor = ui.linkCursor(line.node, pointer.hovered)

  if ui.opensLink(surfaces):
    result.clicked = result.hovered


proc report(ui: var Ui; handle: var Handle; links: LinkReport) =
  handle.hoveredLink = links.hovered
  handle.clickedLink = links.clicked

  if links.cursor.isSome:
    ui.nodes[handle.node].style.cursor = links.cursor


proc linkAt*(
  ui: var Ui;
  site: Id;
  label, url: string;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  let target = if url.len > 0: url else: label
  result = ui.openBox(ui.scopedId(site), label, withClass(linkClass, class), style, false)

  if result.hovered:
    result.hoveredLink = target

  if result.clicked:
    result.clickedLink = target

  ui.defaultCursor(result.node, pointerCursor)
  ui.closeBox(result)
  ui.dragLink(result, target)


template link*(
  ui: var Ui;
  label: string;
  url = "";
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.linkAt(id, label, url, class, style)


{.pop.}

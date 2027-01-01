{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/tables
import std/importutils
import vmath
import ../style
import ../core {.all.}
import scrollboxes {.all.}
import textediting {.all.}
import hyperlinks {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(ScrollFrame)
privateAccess(TextEdit)
privateAccess(TextLayout)
privateAccess(Typing)
privateAccess(Bounds)


proc wrapWidth(ui: Ui; textId: Id; style: ComputedStyle; view: Vec2; wraps: bool): float32 =
  if not wraps:
    return Inf

  let previous = ui.previousBounds.getOrDefault(textId).size.x
  let outer = if previous > 0: previous else: view.x - style.margin.left - style.margin.right
  let inner = outer - style.insets.x

  if inner <= 0:
    return Inf

  inner


proc revealed(offset, low, high, view: float32): float32 =
  if view <= 0:
    return offset

  result = offset

  if high > result + view:
    result = high - view

  if low < result:
    result = low


proc textOrigin(viewport, text: ComputedStyle): Vec2 =
  vec2(
    viewport.padding.left + viewport.border + text.margin.left,
    viewport.padding.top + viewport.border + text.margin.top
  )


proc reveal(
  offset: var Vec2;
  frame: ScrollFrame;
  origin: Vec2;
  geometry: Geometry;
  target: int;
  caretWidth: float32;
  wraps: bool
) =
  let line = geometry.lineOf(target)
  let top = origin.y + geometry.lineTop(line)
  offset.y = revealed(offset.y, top, top + geometry.lineHeight(line), frame.view.y)

  if wraps:
    return

  let left = origin.x + geometry.xOf(target)
  offset.x = revealed(offset.x, left, left + caretWidth, frame.view.x)


proc contentSize(
  viewport, text: ComputedStyle;
  geometry: Geometry;
  textWidth: float32;
  previous: Vec2;
  wraps: bool
): Vec2 =
  let margins = vec2(text.margin.left + text.margin.right, text.margin.top + text.margin.bottom)
  let textHeight = max(geometry.height + text.insets.y, text.minHeight.pixelsOr(0))
  result = previous
  result.y = max(result.y, viewport.insets.y + margins.y + textHeight)

  if not wraps:
    result.x = max(result.x, viewport.insets.x + margins.x + textWidth)


proc editArea(
  ui: var Ui;
  frame: var ScrollFrame;
  offset: var Vec2;
  line: Handle;
  geometry: Geometry;
  textStyle: ComputedStyle;
  moved, wraps: bool
) =
  let caret = ui.caretStyle(line)
  let caretWidth = caret.width.pixelsOr(0)
  let viewport = ui.nodes[frame.viewport.node].style
  let origin = textOrigin(viewport, textStyle)
  let textWidth = geometry.width + caretWidth + textStyle.insets.x
  frame.content = contentSize(viewport, textStyle, geometry, textWidth, frame.content, wraps)

  if moved:
    offset.reveal(frame, origin, geometry, ui.textEdit.target, caretWidth, wraps)

  offset = clampOffset(offset, frame.content, frame.view)
  let visible = offset.y - origin.y .. offset.y - origin.y + frame.view.y
  ui.editParts(geometry, caret, visible, ui.spaceWidth(textStyle))

  if not wraps:
    let minimum = ui.nodes[line.node].style.minWidth.pixelsOr(0)
    ui.nodes[line.node].style.minWidth = max(minimum, textWidth).pixels


proc sizeArea(
  ui: var Ui;
  frame: var ScrollFrame;
  line: Handle;
  geometry: Geometry;
  textStyle: ComputedStyle;
  wraps: bool
) =
  let viewport = ui.nodes[frame.viewport.node].style
  let textWidth = geometry.width + textStyle.insets.x
  frame.content = contentSize(viewport, textStyle, geometry, textWidth, frame.content, wraps)

  if not wraps:
    let minimum = ui.nodes[line.node].style.minWidth.pixelsOr(0)
    ui.nodes[line.node].style.minWidth = max(minimum, textWidth).pixels


proc textAreaAt*(
  ui: var Ui;
  site: Id;
  value: var string;
  offset: var Vec2;
  placeholder: string;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  let id = ui.scopedId(site)
  let classes = withClass(textAreaClass, class)
  let original = value
  let rootStyle = ui.peekStyle(id, withClass(scrollBoxClass, classes), style)
  ui.claimFocus(id, rootStyle.disabled)
  let focused = ui.focusId == id
  let leaving = focused and ui.escapes
  let wraps = rootStyle.wrap
  let horizontal = if wraps: clip else: scroll
  let frameStyle = @style & @[horizontalOverflow(horizontal)]
  var frame = ui.openScrollFrame(id, offset, classes, frameStyle, focused and not leaving)
  let surfaces = [id, frame.body.id, frame.viewport.id]
  let textId = hash((frame.viewport.id, hash("text")))
  let textInline = textProperties(style, [wrap(wraps), ellipsis(false), maxLines(0), textAlign(TextAlign.auto)])
  let textStyle = ui.peekStyle(textId, [widgetTextClass], textInline)
  let view = frame.view - ui.nodes[frame.viewport.node].style.insets
  let layout = TextLayout(
    style: textStyle,
    width: ui.wrapWidth(textId, textStyle, view, wraps),
    page: view.y,
    multiline: true
  )
  let before = ui.textEdit.editState

  if focused:
    discard ui.typeInto(value, layout)

  if leaving:
    ui.blur(id)

  let active = ui.focusId == id

  if active:
    ui.pointLinkedText(rootStyle.autoLink, value, ui.atlas.geometry(value, layout), surfaces, textId)

  let geometry = ui.atlas.geometry(value, layout)
  let moved = ui.textEdit.reveals(before, value != original)
  let line = ui.boxAt(hash("text"), value.shownText(placeholder), textClasses(value, placeholder), textInline)
  ui.fitLine(line)
  let links = ui.editLinks(rootStyle.autoLink, line, value, layout, surfaces, textId)

  if active:
    ui.editArea(frame, offset, line, geometry, textStyle, moved, wraps)
    ui.textEdit.known = value
    ui.focusSeen = true
  else:
    ui.sizeArea(frame, line, geometry, textStyle, wraps)

  ui.closeBox(line)
  ui.showTextCursor(surfaces)
  result = ui.closeScrollBox(frame, offset)
  result.focused = active
  result.changed = value != original
  ui.report(result, links)


template textArea*(
  ui: var Ui;
  value: var string;
  offset: var Vec2;
  placeholder = "";
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.textAreaAt(id, value, offset, placeholder, class, style)


{.pop.}

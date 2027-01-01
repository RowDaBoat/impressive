{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/tables
import std/importutils
import vmath
import ../style
import ../text
import ../core {.all.}
import textediting {.all.}
import hyperlinks {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(TextEdit)
privateAccess(TextLayout)
privateAccess(Typing)
privateAccess(Bounds)


proc scrolled(scroll, caret, caretWidth, content, view: float32; moved: bool): float32 =
  if view <= 0:
    return 0

  result = scroll

  if moved and caret < result:
    result = caret

  if moved and caret + caretWidth > result + view:
    result = caret + caretWidth - view

  result = clamp(result, 0, max(content + caretWidth - view, 0))


proc viewWidth(ui: Ui; field: Handle): float32 =
  let style = ui.nodes[field.node].style
  ui.previousBounds.getOrDefault(field.id).size.x - style.insets.x


proc placeLine(ui: var Ui; line: Handle; scroll: float32) =
  let style = ui.nodes[line.node].style
  let extent = ui.nodes[line.node].shape.width + style.insets.x
  ui.nodes[line.node].style.width = extent.pixels
  ui.nodes[line.node].style.margin.left = style.margin.left - scroll
  ui.nodes[line.node].style.margin.right = style.margin.right + scroll - extent


proc editLine(ui: var Ui; field, line: Handle; geometry: Geometry; textStyle: ComputedStyle; moved: bool): float32 =
  let caret = ui.caretStyle(line)
  let target = geometry.xOf(ui.textEdit.target)
  let caretWidth = caret.width.pixelsOr(0)
  ui.textEdit.scroll = scrolled(ui.textEdit.scroll, target, caretWidth, geometry.width, ui.viewWidth(field), moved)
  ui.editParts(geometry, caret, -Inf.float32 .. Inf.float32, ui.spaceWidth(textStyle))
  ui.textEdit.scroll


proc textInputWithId(
  ui: var Ui;
  id: Id;
  value: var string;
  placeholder: string;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  let classes = withClass(textInputClass, class)
  let original = value
  ui.claimFocus(id, ui.peekStyle(id, classes, style).disabled)
  let focused = ui.focusId == id
  let leaving = focused and ui.escapes
  result = ui.openBox(id, "", classes, style, false, focused = focused and not leaving)
  let textId = hash((id, hash("text")))
  let inherited = textProperties(style, [wrap(false), ellipsis(false), maxLines(0), textAlign(TextAlign.auto)])
  let singleLine = inherited & lineHeight(auto)
  let textStyle = ui.peekStyle(textId, [widgetTextClass], singleLine)
  let layout = TextLayout(style: textStyle, width: Inf, multiline: false)
  let before = ui.textEdit.editState
  var typing: Typing

  if focused:
    typing = ui.typeInto(value, layout)

  if leaving:
    ui.blur(id)

  let active = ui.focusId == id

  if active:
    ui.pointLinkedText(ui.nodes[result.node].style.autoLink, value, ui.atlas.geometry(value, layout), [id], textId)

  let line = ui.boxAt(hash("text"), value.shownText(placeholder), textClasses(value, placeholder), singleLine)
  ui.fitLine(line)
  let links = ui.editLinks(ui.nodes[result.node].style.autoLink, line, value, layout, [id], textId)
  var scroll = 0'f32

  if active:
    let moved = ui.textEdit.reveals(before, value != original)
    scroll = ui.editLine(result, line, ui.atlas.geometry(value, layout), textStyle, moved)
    ui.textEdit.known = value
    ui.focusSeen = true

  ui.placeLine(line, scroll)
  ui.closeBox(line)
  ui.showTextCursor([id])
  ui.closeBox(result)
  result.changed = value != original
  result.submitted = typing.submitted
  ui.report(result, links)


proc textInputAt*(
  ui: var Ui;
  site: Id;
  value: var string;
  placeholder: string;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  ui.textInputWithId(ui.scopedId(site), value, placeholder, class, style)


template textInput*(
  ui: var Ui;
  value: var string;
  placeholder = "";
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.textInputAt(id, value, placeholder, class, style)


{.pop.}

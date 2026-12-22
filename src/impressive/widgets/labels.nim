{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/tables
import std/importutils
import vmath
import ../style
import ../core {.all.}
import textediting {.all.}
import hyperlinks {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(Bounds)
privateAccess(TextLayout)


proc labelLayout(ui: Ui; label: Handle; style: ComputedStyle): TextLayout =
  let size = ui.previousBounds.getOrDefault(label.id).size
  let width = size.x - style.insets.x
  let wrapWidth = if width > 0: width else: Inf
  TextLayout(style: style, width: wrapWidth, page: size.y)


proc textOffset(ui: Ui; label: Handle; style: ComputedStyle): Vec2 =
  let bounds = ui.previousBounds.getOrDefault(label.id)
  bounds.textPosition - bounds.position - vec2(style.border, style.border)


proc selectText(ui: var Ui; label: Handle; content: string; style: ComputedStyle) =
  ui.nodes[label.node].style.clickThrough = false
  ui.showTextCursor([label.id])

  if ui.focusId != label.id:
    return

  let layout = ui.labelLayout(label, style)
  ui.readFrom(content, layout)
  let geometry = ui.atlas.geometry(content, layout)
  let origin = ui.previousBounds.getOrDefault(label.id).textPosition
  ui.pointLinkedLabel(style.autoLink, content, geometry, [label.id], origin)
  ui.selectionParts(
    ui.textEdit,
    geometry,
    -Inf.float32 .. Inf.float32,
    ui.spaceWidth(style),
    ui.textOffset(label, style)
  )
  ui.focusSeen = true


proc textAt*(
  ui: var Ui;
  site: Id;
  content: string;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  let id = ui.scopedId(site)
  ui.claimFocus(id, false)

  if ui.focusId == id and ui.escapes:
    ui.blur(id)

  result = ui.openBox(id, content, withClass(textClass, class), style, false, focused = ui.focusId == id)
  let computed = ui.nodes[result.node].style

  if computed.selectable and not computed.disabled:
    ui.selectText(result, content, computed)
  else:
    ui.blur(id)

  if computed.autoLink:
    ui.linkLabel(result, content, ui.labelLayout(result, computed))

  ui.closeBox(result)


template text*(ui: var Ui; content: string; class: openArray[Class]; style: openArray[Property]): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.textAt(id, content, class, style)


template text*(ui: var Ui; content: string): Handle =
  ui.text(content, [], [])


template text*(ui: var Ui; content: string; class: openArray[Class]): Handle =
  ui.text(content, class, [])


template text*(ui: var Ui; content: string; style: openArray[Property]): Handle =
  ui.text(content, [], style)


template button*(ui: var Ui; label: string; class: openArray[Class]; style: openArray[Property]): Handle =
  ui.box(label, withClass(buttonClass, class), style):
    discard


template button*(ui: var Ui; label: string): Handle =
  ui.button(label, [], [])


template button*(ui: var Ui; label: string; class: openArray[Class]): Handle =
  ui.button(label, class, [])


template button*(ui: var Ui; label: string; style: openArray[Property]): Handle =
  ui.button(label, [], style)


{.pop.}

{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/hashes
import std/sets
import std/macros
import std/strutils
import std/importutils
import ../style
import ../core {.all.}
import textediting {.all.}
import textinputs {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(TextEdit)


proc addChip(chips: var seq[string]; text: string): bool =
  let chip = text.strip

  if chip.len == 0 or chip in chips:
    return false

  chips.add chip
  true


proc caretToEnd(ui: var Ui; text: string) =
  ui.textEdit.anchor = text.len
  ui.textEdit.caret = text.len


proc splitChips(ui: var Ui; chips: var seq[string]; text: var string; delimiters: set[char]): bool =
  if not text.contains(delimiters):
    return false

  let parts = text.split(delimiters)

  for part in parts[0 ..< ^1]:
    result = chips.addChip(part) or result

  text = parts[^1].strip(trailing = false)
  ui.caretToEnd(text)


proc erasesChip(ui: Ui; field: Id; text: string): bool =
  if ui.focusId != field or text.len > 0:
    return false

  for event in ui.keyboard:
    if event.kind == keyDown and event.key == backspaceKey:
      return true


proc chipClosed(ui: var Ui; index: int; label: string): bool =
  let chip = ui.boxAt(hash(index), "", [chipItemClass], [])
  let caption = ui.boxAt(hash("label"), label, [chipLabelClass], [])
  ui.closeBox(caption)
  let close = ui.boxAt(hash("close"), "", [chipCloseClass], [])
  let mark = ui.boxAt(hash("mark"), "", [widgetMarkClass], [])
  ui.closeBox(mark)
  ui.closeBox(close)
  ui.closeBox(chip)
  close.clicked


proc chipItems(ui: var Ui; chips: var seq[string]): bool =
  var closed = -1

  for index, chip in chips:
    if ui.chipClosed(index, chip):
      closed = index

  if closed < 0:
    return false

  chips.delete(closed)
  true


proc focusField(ui: var Ui; root: Handle; field: Id; text: string) =
  if not root.mouseDown:
    return

  ui.focus(field)
  ui.caretToEnd(text)


proc chipOnLeave(ui: var Ui; field: Id; chips: var seq[string]; text: var string; chipOnBlur: bool): bool =
  if ui.focusId == field:
    ui.chipFocus.incl field
    return false

  if field notin ui.chipFocus:
    return false

  ui.chipFocus.excl field

  if not chipOnBlur or ui.escapes or not chips.addChip(text):
    return false

  text = ""
  true


proc chipPlaceholder(chips: seq[string]; placeholder: string): string =
  if chips.len == 0:
    return placeholder


proc chipInputAt*(
  ui: var Ui;
  site: Id;
  chips: var seq[string];
  text: var string;
  placeholder: string;
  delimiters: set[char];
  chipOnBlur: bool;
  class: openArray[Class];
  style: openArray[Property]
): Handle {.discardable.} =
  let id = ui.scopedId(site)
  let field = hash((hash((id, hash("list"))), hash("field")))
  result = ui.openBox(id, "", withClass(chipInputClass, class), style, false, focused = ui.focusId == field)
  ui.focusField(result, field, text)
  let list = ui.boxAt(hash("list"), "", [chipListClass], [])
  var changed = ui.erasesChip(field, text) and chips.len > 0

  if changed:
    chips.setLen(chips.len - 1)

  changed = ui.chipItems(chips) or changed
  let input = ui.textInputWithId(field, text, chips.chipPlaceholder(placeholder), [], [])
  changed = ui.splitChips(chips, text, delimiters) or changed

  if input.submitted and chips.addChip(text):
    text = ""
    changed = true

  changed = ui.chipOnLeave(field, chips, text, chipOnBlur) or changed

  ui.closeBox(list)
  ui.closeBox(result)
  result.changed = changed
  result.submitted = input.submitted


template chipInput*(
  ui: var Ui;
  chips: var seq[string];
  text: var string;
  placeholder = "";
  delimiters = {','};
  chipOnBlur = true;
  class: openArray[Class] = [];
  style: openArray[Property] = []
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.chipInputAt(id, chips, text, placeholder, delimiters, chipOnBlur, class, style)


{.pop.}

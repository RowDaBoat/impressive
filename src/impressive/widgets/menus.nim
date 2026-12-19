import std/hashes
import std/macros
import std/sets
import std/tables
import std/importutils
import ../style
import ../layout
import ../core {.all.}
import common {.all.}

privateAccess(Ui)
privateAccess(Handle)
privateAccess(MenuState)
privateAccess(MenuFrame)
privateAccess(Mouse)


proc enabledStyle(enabled: bool): seq[Property] =
  if not enabled:
    result.add disabled(true)


proc currentMenu(ui: Ui): MenuFrame =
  doAssert ui.menuFrames.len > 0, "menu outside of a menu bar"
  ui.menuFrames[^1]


proc isOpen(frame: MenuFrame; id: Id): bool =
  frame.state.path.len > frame.depth and frame.state.path[frame.depth] == id


proc closeFrom(frame: MenuFrame) =
  if frame.state.path.len > frame.depth:
    frame.state.path.setLen(frame.depth)


proc openAt(frame: MenuFrame; id: Id) =
  frame.closeFrom()
  frame.state.path.add id


proc keyPressed(ui: Ui; key: Key): bool =
  for event in ui.keyboard:
    if event.kind == keyDown and event.key == key and event.modifiers * {control, alt, super} == {}:
      return true


proc pressedOn(ui: Ui; id: Id; key: Key): bool =
  ui.focusId == id and ui.keyPressed(key)


proc entered(ui: Ui; handle: Handle): bool =
  handle.hovered and ui.hoverSince.getOrDefault(handle.id, -1) == ui.time


proc leaveBar(ui: var Ui; frame: MenuFrame; id: Id) =
  if frame.state.path.len == 0 and ui.focusId == id and ui.takeEscape:
    ui.takeFocus(0)


proc trackTitle(ui: var Ui; frame: MenuFrame; id: Id; title: Handle) =
  ui.leaveBar(frame, id)
  let open = frame.isOpen(id)

  if title.clicked and open:
    frame.closeFrom()
    return

  let menuShown = frame.state.path.len > 0
  let switching = menuShown and (ui.entered(title) or ui.focusVisible and ui.focusId == id)
  let opening = ui.pressedOn(id, downKey)

  if not open and (title.clicked or switching or opening):
    frame.openAt(id)
    ui.focusVisible = ui.focusVisible or opening


proc trackSubmenu(ui: var Ui; frame: MenuFrame; id: Id; item: Handle) =
  let opening = item.clicked or ui.pressedOn(id, rightKey)

  if (ui.entered(item) or opening) and not frame.isOpen(id):
    frame.openAt(id)


proc track(ui: var Ui; frame: MenuFrame; id: Id; handle: Handle) =
  if frame.bar:
    ui.trackTitle(frame, id, handle)
  else:
    ui.trackSubmenu(frame, id, handle)


proc switchTitle(ui: var Ui; state: ptr MenuState; step: int) =
  let titles = state.titles
  let index = if state.path.len > 0: titles.find(state.path[0]) else: -1

  if index < 0:
    return

  let target = titles[(index + step + titles.len) mod titles.len]
  state.path = @[target]
  ui.takeFocus(target)
  ui.focusSeen = true
  ui.focusVisible = true


proc closeLevel(ui: var Ui; frame: MenuFrame) =
  frame.state.path.setLen(frame.depth - 1)
  ui.focusVisible = true


proc steerMenu(ui: var Ui; frame: MenuFrame; id: Id; submenu: bool) =
  if ui.pressedOn(id, leftKey) and frame.depth > 1:
    ui.closeLevel(frame)
  elif ui.pressedOn(id, leftKey) and frame.inBar:
    ui.switchTitle(frame.state, -1)
  elif ui.pressedOn(id, rightKey) and frame.inBar and not submenu:
    ui.switchTitle(frame.state, 1)


proc itemLabel(ui: var Ui; label: string; checked: bool) =
  let caption = ui.boxAt(hash("label"), label, [widgetLabelClass], [], checked)
  ui.closeBox(caption)


proc itemMark(ui: var Ui; mark: Class; checked: bool) =
  let slot = ui.boxAt(hash("mark"), "", [menuMarkClass], [], checked)

  if checked:
    ui.part("glyph", mark, [])

  ui.closeBox(slot)


proc itemShortcut(ui: var Ui; shortcut: string) =
  if shortcut.len == 0:
    return

  let caption = ui.boxAt(hash("shortcut"), shortcut, [menuShortcutClass], [])
  ui.closeBox(caption)


proc menuOwner(ui: var Ui; parent: MenuFrame; id: Id; label: string; open: bool; style: seq[Property]): Handle =
  if parent.bar:
    return ui.openBox(id, label, [menuTitleClass], style, open)

  result = ui.openBox(id, "", [menuItemClass], style, open, front = open)
  ui.itemMark(widgetCheckClass, false)
  ui.itemLabel(label, open)
  ui.part("arrow", menuArrowClass, [])


proc listPlacement(parent: MenuFrame; owner: Handle): Placement =
  if parent.bar:
    return below(owner)

  rightOf(owner)


proc openMenuBar*(
  ui: var Ui;
  site: Id;
  state: var MenuState;
  class: openArray[Class];
  style: openArray[Property]
): Handle =
  let id = ui.scopedId(site)
  state.nextTitles.setLen(0)
  ui.menuFrames.add MenuFrame(state: addr state, bar: true)
  ui.openFocusGroup(id, {horizontal}, false)
  ui.openBox(id, "", withClass(menuBarClass, class), style, state.path.len > 0)


proc closeMenuBar*(ui: var Ui; bar: Handle): Handle {.discardable.} =
  let frame = ui.menuFrames.pop()
  swap(frame.state.titles, frame.state.nextTitles)
  ui.closeFocusGroup()
  ui.closeBox(bar)


proc openMenu*(ui: var Ui; label: string; enabled: bool): bool =
  let parent = ui.currentMenu
  let id = ui.scopedId(hash(label))
  let style = enabledStyle(enabled)
  let class = if parent.bar: menuTitleClass else: menuItemClass
  ui.track(parent, id, ui.peekAt(id, [class], style, parent.isOpen(id)))

  if parent.bar:
    parent.state.nextTitles.add id
  else:
    ui.steerMenu(parent, id, true)

  let open = parent.isOpen(id)
  var frame = MenuFrame(state: parent.state, depth: parent.depth + 1, shown: open, inBar: parent.bar or parent.inBar)
  frame.owner = ui.menuOwner(parent, id, label, open, style)

  if open:
    frame.list = ui.overlayAt(hash("list"), parent.listPlacement(frame.owner), [menuListClass], [])
    ui.openFocusGroup(frame.list.id, {vertical}, false)

  ui.menuFrames.add frame
  open


proc closeList(ui: var Ui; frame: MenuFrame) =
  ui.closeFocusGroup()
  let list = ui.closeBox(frame.list)
  let dismissed = list.dismissed(MouseButton.left) or list.dismissed(MouseButton.right)

  if dismissed or ui.takeEscape:
    frame.state.path.setLen(min(frame.state.path.len, frame.depth - 1))


proc closeMenu*(ui: var Ui): Handle {.discardable.} =
  let frame = ui.menuFrames.pop()

  if frame.shown:
    ui.closeList(frame)

  result = ui.closeBox(frame.owner)
  result.checked = frame.shown


proc menuItemAt(ui: var Ui; label: string; checked, enabled: bool): Handle =
  let frame = ui.currentMenu
  let id = ui.scopedId(hash(label))
  let style = enabledStyle(enabled)
  let peeked = ui.peekAt(id, [menuItemClass], style, checked)

  if ui.entered(peeked):
    frame.closeFrom()

  if peeked.clicked:
    frame.state.path.setLen(0)

  ui.steerMenu(frame, id, false)
  peeked


proc drawMenuItem(ui: var Ui; handle: Handle; label, shortcut: string; mark: Class; checked, enabled: bool): Handle =
  result = ui.openBox(handle.id, "", [menuItemClass], enabledStyle(enabled), checked)
  result.changed = handle.clicked
  ui.itemMark(mark, checked)
  ui.itemLabel(label, checked)
  ui.itemShortcut(shortcut)
  ui.closeBox(result)


proc menuItem*(ui: var Ui; label: string; shortcut = ""; checked = false; enabled = true): Handle {.discardable.} =
  let handle = ui.menuItemAt(label, checked, enabled)
  ui.drawMenuItem(handle, label, shortcut, widgetCheckClass, checked, enabled)


proc menuItem*(ui: var Ui; value: var bool; label: string; shortcut = ""; enabled = true): Handle {.discardable.} =
  let handle = ui.menuItemAt(label, value, enabled)

  if handle.clicked:
    value = not value

  ui.drawMenuItem(handle, label, shortcut, widgetCheckClass, value, enabled)


proc menuItem*[T](
  ui: var Ui;
  value: var T;
  option: T;
  label: string;
  shortcut = "";
  enabled = true
): Handle {.discardable.} =
  let handle = ui.menuItemAt(label, value == option, enabled)

  if handle.clicked:
    value = option

  ui.drawMenuItem(handle, label, shortcut, widgetDotClass, value == option, enabled)


proc openContextMenu*(
  ui: var Ui;
  site: Id;
  state: var MenuState;
  trigger: bool;
  class: openArray[Class];
  style: openArray[Property]
): bool =
  let id = ui.scopedId(site)

  if trigger:
    state.path = @[id]
    state.origin = ui.mouse.position

  let open = state.path.len > 0 and state.path[0] == id
  var frame = MenuFrame(state: addr state, depth: 1, shown: open)

  if open:
    frame.list = ui.overlayAt(hash((id, hash("list"))), at(state.origin), withClass(menuListClass, class), style)
    ui.openFocusGroup(frame.list.id, {vertical}, false)

  ui.menuFrames.add frame
  open


proc closeContextMenu*(ui: var Ui): Handle {.discardable.} =
  let frame = ui.menuFrames.pop()

  if frame.shown:
    ui.closeList(frame)

  result = frame.list
  result.checked = frame.shown


template contextMenuAt*(
  ui: var Ui;
  site: Id;
  state: var MenuState;
  trigger: bool;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  if ui.openContextMenu(site, state, trigger, class, style):
    body

  ui.closeContextMenu()


template contextMenu*(ui: var Ui; state: var MenuState; trigger: bool; class: openArray[Class]; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.contextMenuAt(id, state, trigger, class, [], body)


template contextMenu*(ui: var Ui; state: var MenuState; trigger: bool; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.contextMenuAt(id, state, trigger, [], [], body)


template contextMenu*(ui: var Ui; area: Handle; state: var MenuState; class: openArray[Class]; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.contextMenuAt(id, state, area.clicked(MouseButton.right), class, [], body)


template contextMenu*(ui: var Ui; area: Handle; state: var MenuState; body: untyped): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.contextMenuAt(id, state, area.clicked(MouseButton.right), [], [], body)


template menu*(ui: var Ui; label: string; enabled: bool; body: untyped): Handle =
  if ui.openMenu(label, enabled):
    body

  ui.closeMenu()


template menu*(ui: var Ui; label: string; body: untyped): Handle =
  ui.menu(label, true, body)


template menuBarAt*(
  ui: var Ui;
  site: Id;
  state: var MenuState;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  let bar = ui.openMenuBar(site, state, class, style)
  body
  ui.closeMenuBar(bar)


template menuBar*(
  ui: var Ui;
  state: var MenuState;
  class: openArray[Class];
  style: openArray[Property];
  body: untyped
): Handle =
  const site = instantiationInfo(-1, true)
  const id = hash((callSite(ui), callSiteId(site.filename, site.line, site.column)))
  ui.menuBarAt(id, state, class, style, body)


template menuBar*(ui: var Ui; state: var MenuState; body: untyped): Handle =
  ui.menuBar(state, [], [], body)


template menuBar*(ui: var Ui; state: var MenuState; class: openArray[Class]; body: untyped): Handle =
  ui.menuBar(state, class, [], body)

{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/algorithm
import std/json
import std/os
import std/tables
import std/importutils
import vmath
import ../core {.all.}

privateAccess(Ui)

type
  SavedWindow = tuple[title: string; state: WindowState]

const layoutVersion = 1


proc toJson(vector: Vec2): JsonNode =
  %[vector.x, vector.y]


proc toVec2(node: JsonNode): Vec2 =
  let components = node.getElems

  if components.len != 2:
    return vec2(0, 0)

  vec2(components[0].getFloat, components[1].getFloat)


proc toJson(node: DockNode): JsonNode =
  if node.kind == dockTabsKind:
    return %*{
      "tabs": node.tabs,
      "active": node.active,
      "central": node.central,
      "gap": node.gap
    }

  %*{
    "split": $node.orientation,
    "ratio": node.ratio,
    "extent": node.extent,
    "children": [node.children[0].toJson, node.children[1].toJson]
  }


proc toTabs(node: JsonNode): seq[string] =
  for tab in node.getElems:
    result.add tab.getStr


proc toOrientation(node: JsonNode): Orientation =
  if node.getStr == $vertical:
    return vertical

  horizontal


proc toDockNode(node: JsonNode): DockNode =
  let children = node{"children"}.getElems

  if children.len != 2:
    return DockNode(
      kind: dockTabsKind,
      tabs: node{"tabs"}.toTabs,
      active: node{"active"}.getStr,
      central: node{"central"}.getBool,
      gap: node{"gap"}.getBool
    )

  DockNode(
    kind: dockSplitKind,
    orientation: node{"split"}.toOrientation,
    ratio: node{"ratio"}.getFloat(0.5),
    extent: node{"extent"}.getFloat,
    children: @[children[0].toDockNode, children[1].toDockNode]
  )


proc toJson(state: WindowState): JsonNode =
  %*{
    "position": state.position.toJson,
    "size": state.size.toJson,
    "open": state.open,
    "collapsed": state.collapsed,
    "order": state.order
  }


proc toWindowState(node: JsonNode): WindowState =
  WindowState(
    position: node{"position"}.toVec2,
    size: node{"size"}.toVec2,
    open: node{"open"}.getBool(true),
    collapsed: node{"collapsed"}.getBool,
    order: node{"order"}.getInt
  )


proc byOrder(first, second: SavedWindow): int =
  cmp(first.state.order, second.state.order)


proc savedWindows(ui: Ui): seq[SavedWindow] =
  var merged = ui.windowRecords

  for title, state in ui.pendingWindows:
    merged[title] = state

  for title, state in merged:
    result.add (title, state)

  result.sort(byOrder)


proc windowsJson(ui: Ui): JsonNode =
  result = newJObject()

  for index, saved in ui.savedWindows:
    var state = saved.state
    state.order = index + 1
    result[saved.title] = state.toJson


proc saveLayout*(ui: Ui; layout: DockLayout): string =
  let document = %*{
    "version": layoutVersion,
    "central": layout.central,
    "dock": layout.root.toJson,
    "windows": ui.windowsJson
  }

  document.pretty


proc parsed(text: string): JsonNode =
  try:
    result = parseJson(text)
  except CatchableError:
    result = nil


proc loadLayout*(ui: var Ui; text: string; layout: var DockLayout): bool =
  let document = text.parsed

  if document{"version"}.getInt != layoutVersion:
    return false

  layout.root = document{"dock"}.toDockNode
  layout.central = document{"central"}.getBool(layout.central)
  ui.pendingWindows.clear()

  for title, node in document{"windows"}.getFields:
    ui.pendingWindows[title] = node.toWindowState

  true


proc interacting(ui: Ui): bool =
  for id in ui.activeIds:
    if id != 0:
      return true


proc loadLayoutFile(ui: var Ui; path: string; layout: var DockLayout) =
  ui.persistenceLoaded = true

  if fileExists(path):
    discard ui.loadLayout(readFile(path), layout)

  ui.persistedLayout = layout


proc sameNode(first, second: DockNode): bool =
  if first.kind != second.kind:
    return false

  if first.kind == dockTabsKind:
    return first.tabs == second.tabs and
      first.active == second.active and
      first.central == second.central and
      first.gap == second.gap

  first.orientation == second.orientation and
    first.ratio == second.ratio and
    first.extent == second.extent and
    first.children.len == second.children.len and
    first.children.len == 2 and
    first.children[0].sameNode(second.children[0]) and
    first.children[1].sameNode(second.children[1])


proc layoutChanged(ui: Ui; layout: DockLayout): bool =
  ui.persistedLayout.central != layout.central or
    not ui.persistedLayout.root.sameNode(layout.root) or
    ui.persistedWindows != ui.windowRecords


proc persistLayout*(ui: var Ui; path: string; layout: var DockLayout) =
  if not ui.persistenceLoaded:
    ui.loadLayoutFile(path, layout)
    return

  if ui.interacting or not ui.layoutChanged(layout):
    return

  writeFile(path, ui.saveLayout(layout))
  ui.persistedLayout = layout
  ui.persistedWindows = ui.windowRecords


{.pop.}

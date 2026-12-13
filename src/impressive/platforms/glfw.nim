when not defined(features.impressive.nglfw):
  {.error: "impressive/platforms/glfw needs the nglfw feature".}

import std/tables
import nglfw
import ../../impressive

const
  resizeDiagonalShape = 0x00036007
  resizeAntiDiagonalShape = 0x00036008

var pending: seq[(Window, Event)]
var listening: seq[Window]
var cursors: array[MouseCursor, CursorHandle]
var shownCursors: Table[Window, MouseCursor]

proc toMouseButton(button: cint): MouseButton =
  case button
  of MOUSE_BUTTON_RIGHT: right
  of MOUSE_BUTTON_MIDDLE: middle
  else: left

proc onCursorPos(window: Window; x, y: cdouble) {.cdecl.} =
  pending.add (window, Event(kind: mouseMove, position: vec2(x.float32, y.float32)))

proc onMouseButton(window: Window; button, action, modifiers: cint) {.cdecl.} =
  let event =
    if action == PRESS: Event(kind: mouseDown, button: toMouseButton(button))
    else: Event(kind: mouseUp, button: toMouseButton(button))
  pending.add (window, event)

proc onScroll(window: Window; x, y: cdouble) {.cdecl.} =
  pending.add (window, Event(kind: mouseScroll, delta: vec2(x.float32, y.float32)))

proc listen(window: Window) =
  if window notin listening:
    discard window.setCursorPosCallback(onCursorPos)
    discard window.setMouseButtonCallback(onMouseButton)
    discard window.setScrollCallback(onScroll)
    listening.add window

proc events*(window: Window): seq[Event] =
  window.listen()
  var remaining: seq[(Window, Event)]
  for (source, event) in pending:
    if source == window:
      result.add event
    else:
      remaining.add (source, event)
  pending = remaining

proc size*(window: Window): Vec2 =
  var width, height: cint
  window.getWindowSize(addr width, addr height)
  vec2(width.float32, height.float32)

proc framebufferSize*(window: Window): IVec2 =
  var width, height: cint
  window.getFramebufferSize(addr width, addr height)
  ivec2(width, height)

proc scale*(window: Window): float32 =
  let size = window.size
  if size.x > 0: window.framebufferSize.x.float32 / size.x else: 1.0

proc shape(cursor: MouseCursor): cint =
  case cursor
  of arrowCursor: ARROW_CURSOR
  of horizontalCursor: HRESIZE_CURSOR
  of verticalCursor: VRESIZE_CURSOR
  of diagonalCursor: resizeDiagonalShape
  of antiDiagonalCursor: resizeAntiDiagonalShape

proc handle(cursor: MouseCursor): CursorHandle =
  if cursors[cursor] == nil:
    cursors[cursor] = createStandardCursor(cursor.shape)

  cursors[cursor]

proc setCursor*(window: Window; cursor: MouseCursor) =
  if shownCursors.getOrDefault(window, arrowCursor) == cursor:
    return

  window.setCursor(cursor.handle)
  shownCursors[window] = cursor

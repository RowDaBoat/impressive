{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

when not defined(features.impressive.nglfw):
  {.error: "impressive/platforms/glfw needs the nglfw feature".}

import std/tables
import std/unicode
import nglfw
import ../../impressive
import systemdrags

when defined(wayland):
  import std/macros
  import std/os

const
  resizeDiagonalShape = 0x00036007
  resizeAntiDiagonalShape = 0x00036008
  resizeAllShape = 0x00036009
  notAllowedShape = 0x0003600A
  glfwPreciseScale = 10'f32
  keyCodes = [
    (KEY_BACKSPACE, backspaceKey),
    (KEY_DELETE, deleteKey),
    (KEY_LEFT, leftKey),
    (KEY_RIGHT, rightKey),
    (KEY_UP, upKey),
    (KEY_DOWN, downKey),
    (KEY_HOME, homeKey),
    (KEY_END, endKey),
    (KEY_PAGE_UP, pageUpKey),
    (KEY_PAGE_DOWN, pageDownKey),
    (KEY_ENTER, enterKey),
    (KEY_KP_ENTER, enterKey),
    (KEY_ESCAPE, escapeKey),
    (KEY_TAB, tabKey),
    (KEY_SPACE, spaceKey),
    (KEY_A, aKey),
    (KEY_C, cKey),
    (KEY_V, vKey),
    (KEY_X, xKey),
    (KEY_Z, zKey)
  ]

var pending: seq[(Window, Event)]
var listening: seq[Window]
var cursors: array[MouseCursor, CursorHandle]
var shownCursors: Table[Window, MouseCursor]
var held: Table[Window, set[Modifier]]


proc toMouseButton(button: cint): MouseButton =
  case button
  of MOUSE_BUTTON_RIGHT: right
  of MOUSE_BUTTON_MIDDLE: middle
  else: left


proc toModifiers(modifiers: cint): set[Modifier] =
  if (modifiers and MOD_SHIFT) != 0:
    result.incl shift

  if (modifiers and MOD_CONTROL) != 0:
    result.incl control

  if (modifiers and MOD_ALT) != 0:
    result.incl alt

  if (modifiers and MOD_SUPER) != 0:
    result.incl super


proc pressed(window: Window; left, right: cint): bool =
  window.getKey(left) == PRESS or window.getKey(right) == PRESS


proc heldModifiers(window: Window): set[Modifier] =
  if window.pressed(KEY_LEFT_SHIFT, KEY_RIGHT_SHIFT):
    result.incl shift

  if window.pressed(KEY_LEFT_CONTROL, KEY_RIGHT_CONTROL):
    result.incl control

  if window.pressed(KEY_LEFT_ALT, KEY_RIGHT_ALT):
    result.incl alt

  if window.pressed(KEY_LEFT_SUPER, KEY_RIGHT_SUPER):
    result.incl super


proc queue(window: Window; event: Event) =
  var stamped = event
  stamped.time = getTime().float64
  pending.add (window, stamped)


proc onCursorPos(window: Window; x, y: cdouble) {.cdecl.} =
  window.queue Event(kind: mouseMove, position: vec2(x.float32, y.float32), modifiers: window.heldModifiers)


proc onMouseButton(window: Window; button, action, modifiers: cint) {.cdecl.} =
  let event =
    if action == PRESS: Event(kind: mouseDown, button: toMouseButton(button), modifiers: toModifiers(modifiers))
    else: Event(kind: mouseUp, button: toMouseButton(button), modifiers: toModifiers(modifiers))
  window.queue event


proc onKey(window: Window; key, scancode, action, modifiers: cint) {.cdecl.} =
  if action == RELEASE:
    return

  for (code, mapped) in keyCodes:
    if code == key:
      window.queue Event(kind: keyDown, key: mapped, modifiers: toModifiers(modifiers))


proc onCharacter(window: Window; codepoint: cuint) {.cdecl.} =
  window.queue Event(kind: character, rune: Rune(codepoint.int32))


when defined(macosx):
  type
    ObjcSend = proc (receiver, selector: pointer): pointer {.cdecl.}
    ObjcSendBool = proc (receiver, selector: pointer): bool {.cdecl.}

  var objcSend {.importc: "objc_msgSend", header: "<objc/message.h>".}: pointer

  proc objcClass(name: cstring): pointer {.importc: "objc_getClass", header: "<objc/runtime.h>".}
  proc selector(name: cstring): pointer {.importc: "sel_registerName", header: "<objc/runtime.h>".}


  proc preciseScroll(): bool =
    let application = cast[ObjcSend](objcSend)(objcClass("NSApplication"), selector("sharedApplication"))
    let event = cast[ObjcSend](objcSend)(application, selector("currentEvent"))

    if event == nil:
      return false

    cast[ObjcSendBool](objcSend)(event, selector("hasPreciseScrollingDeltas"))
else:
  proc preciseScroll(): bool =
    false


proc scrollPixels(delta: Vec2): Vec2 =
  if preciseScroll():
    return delta * glfwPreciseScale

  vec2(0, 0)


proc onScroll(window: Window; x, y: cdouble) {.cdecl.} =
  let delta = vec2(x.float32, y.float32)
  window.queue Event(kind: mouseScroll, delta: delta, pixels: delta.scrollPixels, modifiers: window.heldModifiers)


proc listen(window: Window) =
  if window notin listening:
    discard window.setCursorPosCallback(onCursorPos)
    discard window.setMouseButtonCallback(onMouseButton)
    discard window.setScrollCallback(onScroll)
    discard window.setKeyCallback(onKey)
    discard window.setCharCallback(onCharacter)
    listening.add window


when defined(wayland):
  macro glfwSources(): string =
    let bindings = bindSym("getWaylandWindow").getImpl.lineInfoObj.filename
    newLit bindings.parentDir.parentDir / "glfw" / "src"


  {.compile("glfwdevice.c", "-I" & glfwSources()).}


  proc impressiveGlfwDataDevice(): pointer {.importc, cdecl.}


proc native(window: Window): NativeWindow =
  when defined(windows):
    NativeWindow(window: window.getWin32Window)
  elif defined(macosx):
    NativeWindow(window: cast[pointer](window.getCocoaWindow))
  elif defined(wayland):
    NativeWindow(
      display: getWaylandDisplay(),
      window: window.getWaylandWindow,
      dataDevice: impressiveGlfwDataDevice()
    )
  else:
    NativeWindow(display: getX11Display(), window: cast[pointer](window.getX11Window))


proc pollModifiers(window: Window) =
  let modifiers = window.heldModifiers

  if held.getOrDefault(window) == modifiers:
    return

  held[window] = modifiers
  var x, y: cdouble
  window.getCursorPos(addr x, addr y)
  window.queue Event(kind: mouseMove, position: vec2(x.float32, y.float32), modifiers: modifiers)


proc events*(window: Window): seq[Event] =
  window.listen()
  window.pollModifiers()
  var remaining: seq[(Window, Event)]

  for (source, event) in pending:
    if source == window:
      result.add event
    else:
      remaining.add (source, event)

  pending = remaining
  result.add window.native.dragEvents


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
  of arrowCursor, hiddenCursor: ARROW_CURSOR
  of horizontalCursor: HRESIZE_CURSOR
  of verticalCursor: VRESIZE_CURSOR
  of diagonalCursor: resizeDiagonalShape
  of antiDiagonalCursor: resizeAntiDiagonalShape
  of textCursor: IBEAM_CURSOR
  of pointerCursor: HAND_CURSOR
  of crosshairCursor: CROSSHAIR_CURSOR
  of moveCursor: resizeAllShape
  of notAllowedCursor: notAllowedShape


proc handle(cursor: MouseCursor): CursorHandle =
  if cursors[cursor] == nil:
    cursors[cursor] = createStandardCursor(cursor.shape)

  cursors[cursor]


proc readClipboard(window: Window): string =
  let text = window.getClipboardString()

  if text.isNil:
    return ""

  $text


proc clipboard*(window: Window): Clipboard =
  Clipboard(
    read: proc (): string = window.readClipboard(),
    write: proc (text: string) = window.setClipboardString(text.cstring)
  )


proc systemDrag*(window: Window): SystemDrag =
  window.native.systemDrag


proc setCursor*(window: Window; cursor: MouseCursor) =
  let shown = shownCursors.getOrDefault(window, arrowCursor)

  if shown == cursor:
    return

  if cursor == hiddenCursor:
    window.setInputMode(CURSOR, CURSOR_HIDDEN)
  elif shown == hiddenCursor:
    window.setInputMode(CURSOR, CURSOR_NORMAL)

  window.setCursor(cursor.handle)
  shownCursors[window] = cursor


{.pop.}

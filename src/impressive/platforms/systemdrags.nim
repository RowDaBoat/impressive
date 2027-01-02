import ../../impressive

when defined(macosx):
  {.passL: "-framework Cocoa".}
  {.compile("systemdrags/macos.m", "-fobjc-arc").}
  static: discard staticRead("systemdrags/macos.m")
elif defined(windows):
  {.passL: "-lole32 -lshell32 -luuid -luser32".}
  {.compile: "systemdrags/windows.c".}
  static: discard staticRead("systemdrags/windows.c")
elif defined(wayland):
  {.passL: "-lwayland-client".}
  {.compile: "systemdrags/wayland.c".}
  static: discard staticRead("systemdrags/wayland.c")
else:
  {.passL: "-lX11".}
  {.compile: "systemdrags/x11.c".}
  static: discard staticRead("systemdrags/x11.c")

type
  NativeWindow* = object
    display*: pointer
    window*: pointer
    dataDevice*: pointer

  NativeContent {.bycopy.} = object
    files: cstringArray
    fileCount: cint
    url: cstring
    text: cstring

  Listener = proc (window: pointer; phase: cint; x, y: cdouble; content: NativeContent) {.cdecl.}

const
  movePhase = 0
  leavePhase = 1
  releasePhase = 2

var pending: seq[(pointer, Event)]


proc impressiveDragAttach(display, window: pointer; listener: Listener) {.importc, cdecl.}


proc impressiveDragPoll(window: pointer) {.importc, cdecl.}


proc impressiveDragAnswer(window: pointer; accepted: bool) {.importc, cdecl.}


proc impressiveDragStart(window: pointer; content: NativeContent): bool {.importc, cdecl.}


when defined(wayland):
  proc impressiveDragPark(dataDevice: pointer) {.importc, cdecl.}


proc toContent(native: NativeContent): DragContent =
  DragContent(files: native.files.cstringArrayToSeq(native.fileCount), url: $native.url, text: $native.text)


proc toEvent(phase: cint; place: Vec2; native: NativeContent): Event =
  case phase
  of movePhase: Event(kind: dragMove, place: place, content: native.toContent)
  of leavePhase: Event(kind: dragLeave)
  of releasePhase: Event(kind: dragRelease, place: place, content: native.toContent)
  else: Event(kind: mouseUp, button: MouseButton.left)


proc onDrag(window: pointer; phase: cint; x, y: cdouble; content: NativeContent) {.cdecl.} =
  pending.add (window, phase.toEvent(vec2(x.float32, y.float32), content))


proc attach(native: NativeWindow) =
  native.display.impressiveDragAttach(native.window, onDrag)

  when defined(wayland):
    native.dataDevice.impressiveDragPark()


proc dragEvents*(native: NativeWindow): seq[Event] =
  native.attach()
  native.window.impressiveDragPoll()
  var remaining: seq[(pointer, Event)]

  for (source, event) in pending:
    if source == native.window:
      result.add event
    else:
      remaining.add (source, event)

  pending = remaining


proc start(window: pointer; content: DragContent): bool =
  let files = content.files.allocCStringArray
  defer: files.deallocCStringArray

  window.impressiveDragStart(NativeContent(
    files: files,
    fileCount: content.files.len.cint,
    url: content.url.cstring,
    text: content.text.cstring
  ))


proc systemDrag*(native: NativeWindow): SystemDrag =
  native.attach()

  SystemDrag(
    start: proc (content: DragContent): bool = native.window.start(content),
    answer: proc (accepted: bool) = native.window.impressiveDragAnswer(accepted)
  )

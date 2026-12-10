import nglfw
import opengl
import impressive
import impressive/renderers/gl
import impressive/platforms/glfw

proc counterButton(ui: var Ui; clicks: var int) =
  let button = ui.button("Clicked " & $clicks & " times", style = Style(
    background: color(0.2, 0.2, 0.25),
    width: 200,
    height: 80,
    hover: Style(background: color(0.3, 0.3, 0.4)),
    active: Style(background: color(0.15, 0.15, 0.2))
  ))

  if button.clicked:
    inc clicks
    echo "Clicked"

if not init():
  quit "Failed to initialize GLFW"

windowHint(CONTEXT_VERSION_MAJOR, 3)
windowHint(CONTEXT_VERSION_MINOR, 3)
windowHint(OPENGL_PROFILE, OPENGL_CORE_PROFILE)
windowHint(OPENGL_FORWARD_COMPAT, TRUE)

let window = createWindow(800, 600, "Impressive", nil, nil)
window.makeContextCurrent()
loadExtensions()

var ui = newImpressive()
let renderer = newGlRenderer()
var clicks = 0

while not window.windowShouldClose():
  let drawList = ui.frame(window.events, window.size, window.scale):
    counterButton(ui, clicks)

  glClearColor(0, 0, 0, 1)
  glClear(GL_COLOR_BUFFER_BIT)
  renderer.draw(drawList, window.framebufferSize)
  window.swapBuffers()
  pollEvents()

window.destroyWindow()
terminate()

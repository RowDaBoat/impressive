import nglfw
import opengl

if not init():
  quit "Failed to initialize GLFW"

let window = createWindow(800, 600, "Impressive", nil, nil)
window.makeContextCurrent()
loadExtensions()

while not window.windowShouldClose():
  glClearColor(0, 0, 0, 1)
  glClear(GL_COLOR_BUFFER_BIT)
  window.swapBuffers()
  pollEvents()

window.destroyWindow()
terminate()

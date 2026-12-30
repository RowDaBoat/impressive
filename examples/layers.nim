{.localPassC: "-O3".}
{.push stackTrace: off, lineTrace: off.}

import std/math
import std/strutils
import nglfw
import opengl
import impressive
import impressive/renderers/gl
import impressive/platforms/glfw
import waves

const
  sans = font(staticRead("fonts/Roboto-Medium.ttf"), 12, 14, 16)
  mono = font(staticRead("fonts/JetBrainsMono-Regular.ttf"), 12)

const
  group = class("group")
  stack = class("stack")
  caption = class("caption")
  amount = class("amount")
  field = class("field")
  tile = class("tile")
  card = class("card")
  badge = class("badge")

const
  fruits = ["Apple", "Banana", "Cherry", "Grape", "Pear"]
  eyeDistance = 800'f32

type
  LayerControls = object
    open: bool = true
    position: Vec2
    rotation: Vec3
    scale: float32 = 1
    opacity: float32 = 1
    blur: float32
    backdropBlur: float32

  State = object
    controls: WindowState
    transformed: WindowState
    base: LayerControls
    window: LayerControls
    card: LayerControls
    badge: LayerControls
    volume: float32
    clicks: int
    fruit: int
    fruitList: DropdownState

let
  panelColor = color(0.12, 0.12, 0.15, 0.8)
  solidColor = color(0.14, 0.14, 0.18)
  edgeColor = color(0.22, 0.22, 0.28)
  trackColor = color(0.18, 0.18, 0.23)
  accentColor = color(0.30, 0.60, 1.00)
  accentHover = color(0.45, 0.70, 1.00)
  mutedColor = color(0.60, 0.60, 0.68)
  white = color(1, 1, 1)
  windowShadow = boxShadow(vec2(0, 8), 24, color(0, 0, 0, 0.5))
  popupShadow = boxShadow(vec2(0, 4), 12, color(0, 0, 0, 0.4))

let theme = newTheme([
  rule(group, [
    clickThrough true,
    gap 12,
    align Align.center
  ]),
  rule(stack, [
    clickThrough true,
    direction column,
    gap 8
  ]),
  rule(caption, [
    font sans,
    fontSize 14,
    textColor mutedColor
  ]),
  rule(amount, [
    font mono,
    fontSize 12,
    width 40,
    textColor mutedColor
  ]),
  rule(field, [
    font sans,
    fontSize 12,
    width 70,
    textColor mutedColor
  ]),
  rule(scrollbarClass and widgetVerticalClass, [
    width 6
  ]),
  rule(scrollbarClass > widgetThumbClass, [
    radius 3,
    background mutedColor
  ]),
  rule(collapsingHeaderClass, [
    gap 6
  ]),
  rule(collapsingBarClass, [
    padding(4, 6),
    gap 6,
    radius 4,
    background trackColor
  ]),
  rule(collapsingBarClass > widgetLabelClass, [
    font sans,
    fontSize 14
  ]),
  rule(collapsingBodyClass, [
    direction column,
    gap 4,
    padding(4, 6)
  ]),
  rule(tile, [
    width 72,
    height 48,
    radius 8,
    border 1,
    borderColor white
  ]),
  rule(card, [
    zOrder 1,
    direction column,
    gap 8,
    padding 12,
    radius 10,
    border 1,
    borderColor edgeColor,
    background solidColor,
    popupShadow
  ]),
  rule(badge, [
    font sans,
    fontSize 12,
    padding(4, 8),
    radius 10,
    background accentColor
  ]),
  rule(windowClass, [
    background panelColor,
    radius 8,
    border 1,
    borderColor edgeColor,
    windowShadow,
    front [
      borderColor accentColor
    ]
  ]),
  rule(windowClass > windowTitleClass, [
    padding(4, 6),
    gap 6,
    radius(7, 7, 0, 0),
    background trackColor,
    checked [
      radius 7
    ]
  ]),
  rule(windowTitleClass > windowCaptionClass, [
    font sans,
    fontSize 14
  ]),
  rule(windowClass > windowBodyClass, [
    direction column,
    padding 12,
    gap 12
  ]),
  rule(buttonClass, [
    font sans,
    fontSize 14,
    padding(6, 12),
    radius 6,
    background accentColor,
    hover [
      background accentHover
    ]
  ]),
  rule(sliderClass, [
    width 160,
    height 16
  ]),
  rule(widgetTrackClass, [
    height 6,
    radius 3,
    background trackColor
  ]),
  rule(widgetTrackClass > widgetFillClass, [
    radius 3,
    background accentColor
  ]),
  rule(sliderClass > widgetKnobClass, [
    width 16,
    height 16,
    radius 8,
    background white
  ]),
  rule(dropdownClass, [
    width 140,
    padding(6, 10),
    radius 6,
    background trackColor
  ]),
  rule(dropdownLabelClass, [
    font sans,
    fontSize 14
  ]),
  rule(dropdownListClass, [
    direction column,
    padding 4,
    radius 6,
    border 1,
    borderColor edgeColor,
    background solidColor,
    popupShadow
  ]),
  rule(dropdownOptionClass, [
    padding(4, 8),
    radius 4,
    hover [
      background accentColor
    ]
  ])
])


proc initialState(): State =
  State(
    controls: WindowState(
      position: vec2(16, 16),
      size: vec2(350, 710)
    ),
    transformed: WindowState(
      position: vec2(600, 200),
      size: vec2(400, 330)
    ),
    base: LayerControls(open: false),
    badge: LayerControls(open: false),
    window: LayerControls(
      rotation: vec3(0, 25, 0),
      opacity: 0.9,
      backdropBlur: 16
    ),
    card: LayerControls(
      rotation: vec3(0, 0, -3),
      scale: 0.85
    ),
    volume: 0.4
  )


proc matrix(layer: LayerControls): Mat4 =
  let rotation = layer.rotation * (PI.float32 / 180)
  translate(vec3(layer.position.x, layer.position.y, 0)) * perspective(eyeDistance) *
    rotateX(rotation.x) * rotateY(rotation.y) * rotateZ(rotation.z) *
    scale(vec3(layer.scale, layer.scale, 1))


proc effects(layer: LayerControls): seq[Property] =
  @[
    opacity(layer.opacity),
    blur(layer.blur),
    backdropBlur(layer.backdropBlur),
    transform(layer.matrix)
  ]


proc valueSlider(ui: var Ui; name: string; value: var float32; low, high: float32; decimals = 0) =
  ui.keyed(name):
    ui.box([group]):
      ui.text(name, [field])
      ui.slider(value, low, high)
      ui.text(value.formatFloat(ffDecimal, decimals).strip(leading = false, chars = {'.'}), [amount])


proc layerControls(ui: var Ui; name: string; layer: var LayerControls) =
  ui.keyed(name):
    ui.collapsingHeader(layer.open, name):
      ui.valueSlider("Position X", layer.position.x, -300, 300)
      ui.valueSlider("Position Y", layer.position.y, -300, 300)
      ui.valueSlider("Rotation X", layer.rotation.x, -180, 180)
      ui.valueSlider("Rotation Y", layer.rotation.y, -180, 180)
      ui.valueSlider("Rotation Z", layer.rotation.z, -180, 180)
      ui.valueSlider("Scale", layer.scale, 0.1, 3, 2)
      ui.valueSlider("Opacity", layer.opacity, 0, 1, 2)
      ui.valueSlider("Blur", layer.blur, 0, 64)
      ui.valueSlider("Backdrop blur", layer.backdropBlur, 0, 64)

      if ui.button("Reset").clicked:
        layer = LayerControls()


proc tiles(ui: var Ui) =
  ui.box([tile], [background color(0.85, 0.30, 0.30)]):
    discard

  ui.box([tile], [
    margin(16, 0, 0, -40),
    background color(0.30, 0.70, 0.40)
  ]):
    discard


proc controlsWindow(ui: var Ui; state: var State) =
  ui.window(state.controls, "Layers", [overflow scroll]):
    ui.box([stack]):
      ui.layerControls("Base", state.base)
      ui.layerControls("Window", state.window)
      ui.layerControls("Card", state.card)
      ui.layerControls("Floating layer", state.badge)


proc cardLayer(ui: var Ui; state: var State) =
  ui.layer([card], state.card.effects):
    ui.text("A layer inside the window's layout", [caption])

    ui.box([group]):
      ui.box():
        ui.tiles()

      if ui.button("Clicked " & $state.clicks & " times").clicked:
        inc state.clicks


proc fruitPicker(ui: var Ui; state: var State): Handle =
  ui.box([group]):
    ui.dropdown(state.fruit, state.fruitList, fruits[state.fruit]):
      for index, fruit in fruits:
        ui.option(index, fruit)

    ui.text("its list follows the window", [caption])


proc windowContent(ui: var Ui; state: var State) =
  ui.cardLayer(state)
  let picker = ui.fruitPicker(state)
  ui.slider(state.volume, 0, 1)

  ui.layer(rightOf(picker, vec2(24, 0)), [badge], state.badge.effects):
    ui.text("floating layer")


proc transformedWindow(ui: var Ui; state: var State) =
  ui.window(state.transformed, "Transformed window", @[overflow(spill)] & state.window.effects):
    ui.box([stack]):
      ui.windowContent(state)


proc showcase(ui: var Ui; state: var State) =
  ui.base(state.base.effects)

  ui.box([stack], [padding(16, 16, 16, 380)]):
    ui.text("The base layer, under every window", [caption])

    if ui.button("Clicked " & $state.clicks & " times").clicked:
      inc state.clicks

  ui.controlsWindow(state)
  ui.transformedWindow(state)


if not init():
  quit "Failed to initialize GLFW"

windowHint(CONTEXT_VERSION_MAJOR, 3)
windowHint(CONTEXT_VERSION_MINOR, 3)
windowHint(OPENGL_PROFILE, OPENGL_CORE_PROFILE)
windowHint(OPENGL_FORWARD_COMPAT, TRUE)

let window = createWindow(1200, 800, "Impressive layers", nil, nil)
window.makeContextCurrent()
loadExtensions()

let renderer = newGlRenderer()
let atlas = newAtlas([sans, mono], maxSize = renderer.maxTextureSize)
var backdrop = newWaves()
var ui = newImpressive(atlas, theme)
var state = initialState()
var lastFrame = getTime()

while not window.windowShouldClose():
  let time = getTime()
  let delta = float32(time - lastFrame)
  lastFrame = time
  let drawList = ui.frame(window.events, window.size, window.scale):
    ui.showcase(state)

  window.setCursor(ui.mouseCursor)
  glClearColor(0, 0, 0, 1)
  glClear(GL_COLOR_BUFFER_BIT)
  backdrop.draw(window.framebufferSize, time.float32, delta, vec2(0, 0))
  renderer.draw(drawList, window.framebufferSize)
  window.swapBuffers()
  waitEventsTimeout(0.001)

window.destroyWindow()
terminate()


{.pop.}
